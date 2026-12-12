-- FinWare KeySystem - standalone native key UI, no RUI dependency.
-- This is the script uploaded to Aegis as the key-system UI.
-- It validates against the Aegis key-system id, then runs each linked loader.

-- ============ config ============
local KEY_SYSTEM_ID = "QhEnmpFVE9"
local DISCORD = "https://discord.com/users/619377179318288384"

local PRIMARY_WORKER_URL = "https://finware-payload.lukejohn0509.workers.dev"
local BACKUP_WORKER_URL = "https://payload.finware-1be.workers.dev"
local WORKER_URL = PRIMARY_WORKER_URL
local VALIDATE_URL = "https://api.aegisloader.com/api/validate/" .. KEY_SYSTEM_ID
local GATE_URL = "https://api.aegisloader.com/gate/" .. KEY_SYSTEM_ID
local LINKED_LOADERS = {
    "https://api.aegisloader.com/loader/GAOJcviXRq",
}

local MESSAGES = {
    ["key required"] = "Enter a key first.",
    ["invalid key"] = "That key is invalid.",
    ["key banned"] = "That key is banned.",
    ["key expired"] = "That key expired.",
    ["key locked to another device"] = "That key is locked to another device.",
    ["key unavailable"] = "Key server is unavailable, try again.",
    retry = "Could not reach the key server, try again."
}

local NOTES = {
    "Enter your key, or get one through the ad gate.",
    "Key required. No key yet? Press Get key.",
    "One key, one device. Your game loads after this.",
    "Unlock FinWare to launch the script for this game.",
    "Paste your key below or clear the ad gate.",
}

-- ============ services ============
local Http = game:GetService("HttpService")
local RbxAnalytics = game:GetService("RbxAnalyticsService")
local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")
local StarterGui = game:GetService("StarterGui")
local LocalPlayer = Players.LocalPlayer

local genv = getgenv and getgenv() or _G
local adBusy = false

-- multiple execution protection: drop any previous gate before creating a new one
if genv.FINWARE_GATE_ACTIVE then
    local oldGui = genv.FINWARE_GATE_GUI
    if oldGui then pcall(function() oldGui:Destroy() end) end
    genv.FINWARE_GATE_ACTIVE = false
end
if genv.FINWARE_GATE_ACTIVE then return end
genv.FINWARE_GATE_ACTIVE = true
genv.FINWARE_GATE_PUBLISHED = false

-- A token from an earlier execution lives in getgenv and can outlive its own
-- five-minute expiry. Clear it so the handshake wait below observes this run's
-- keyevent reply instead of handing a stale token to the mint.
genv.FINWARE_LOAD_TOKEN = nil
genv.FINWARE_WORKER_URL = nil

-- The gate line is the first thing the worker sees for a run. Name the place
-- the same way the loader does; an unmapped place stays an empty hint.
local PLACE_GAMES = {
    [130878180532794] = "RoChess",
    [99793886804887] = "Minesweeper.Duels",
    [89083628291452] = "Chess.Duels",
    [99228700827400] = "ChessBattle",
    [80635699394381] = "BloxChess",
    [125517737144798] = "WordConnect",
    [108355946845857] = "FindTheAnomaly",
    [104950695908342] = "FindTheAnomaly",
    [100215606043861] = "FindTheAnomaly",
    [79041347180731] = "Checkmate",
    [73274756083320] = "StayAlive",
    [86705457545926] = "Chess",
    [102109493161335] = "ChessLeague",
    [139394516128799] = "ChessClub",
}
-- game tile art by name: fill with each game's icon asset id as it lands;
-- cards fall back to the F mark until then
local GAME_IMAGES = {
    ["RoChess"] = "rbxassetid://139886342440670",
    ["Minesweeper.Duels"] = "rbxassetid://84878936688492",
    ["Chess.Duels"] = "rbxassetid://83385161243314",
    ["ChessBattle"] = "rbxassetid://79245151831250",
    ["BloxChess"] = "rbxassetid://82162824398574",
    ["WordConnect"] = "rbxassetid://75888750127604",
    ["FindTheAnomaly"] = "rbxassetid://120099502803143",
    ["Checkmate"] = "rbxassetid://95063467439577",
    ["StayAlive"] = "rbxassetid://106376081741210",
    ["Chess"] = "https://tr.rbxcdn.com/180DAY-9a8a8b5c96e432cdcb260b7fa48beb9f/256/256/Image/Png/noFilter",
    ["ChessLeague"] = "https://tr.rbxcdn.com/180DAY-f163fe580a06d12fe0c5ac1d9e316b22/256/256/Image/Png/noFilter",
    ["ChessClub"] = "https://tr.rbxcdn.com/180DAY-a89a974014c7faaf58ff6bd1668e60ea/256/256/Image/Png/noFilter",
}
-- hero art by name: same deal, fills in as uploads land
local GAME_HEROES = {
    ["RoChess"] = "rbxassetid://92031822058769",
    ["Minesweeper.Duels"] = "rbxassetid://135987172660066",
    ["Chess.Duels"] = "rbxassetid://78793968465762",
    ["ChessBattle"] = "rbxassetid://112125885735640",
    ["BloxChess"] = "rbxassetid://91898539837506",
    ["WordConnect"] = "rbxassetid://113070542859335",
    ["FindTheAnomaly"] = "rbxassetid://103769529066023",
    ["Checkmate"] = "rbxassetid://137284067991241",
    ["StayAlive"] = "rbxassetid://82175477449339",
    ["Chess"] = "https://tr.rbxcdn.com/180DAY-82313abc6e0d2c13f915e7f694745d2c/768/432/Image/Png/noFilter",
    ["ChessLeague"] = "https://tr.rbxcdn.com/180DAY-d3ff9a2fdf99eeb34983f384f11f47c8/768/432/Image/Png/noFilter",
    ["ChessClub"] = "https://tr.rbxcdn.com/180DAY-ce72d970d9f1c7a81ce57f17a06713f3/768/432/Image/Png/noFilter",
}
-- display titles as on Roblox (registry names above stay the keys)
local GAME_TITLES = {
    ["RoChess"] = "RoChess!",
    ["Minesweeper.Duels"] = "Minesweeper Duels",
    ["Chess.Duels"] = "Chess Duels",
    ["ChessBattle"] = "Chess Battle",
    ["BloxChess"] = "ChessBlox [UPDATE 2]",
    ["WordConnect"] = "Word Connect",
    ["FindTheAnomaly"] = "Find The Anomaly",
    ["Checkmate"] = "Checkmate! [Chess]",
    ["StayAlive"] = "Stay Alive",
    ["Chess"] = "Chess",
    ["ChessLeague"] = "Chess League",
    ["ChessClub"] = "Chess Club",
}
local GAME_DESCS = {
    ["RoChess"] = "FinWare chess helper for RoChess. Powered by embedded LuaShark (Top 3 Moves). Best moves, engine arrows, threat warnings, PV line, eval bar, and optional auto-play.",
    ["Checkmate"] = "FinWare chess helper for Checkmate. Powered by embedded LuaShark. Best moves, engine arrows, threat warnings, eval bar, and optional auto-play.",
    ["Chess.Duels"] = "FinWare chess helper for Chess Duels. Powered by embedded LuaShark. Best moves, engine arrows, threat highlights, a right-side eval bar, and optional auto-play.",
    ["ChessBattle"] = "FinWare chess helper for Chess Battle. Embedded LuaShark plus the game's own analysis engine and hint endpoint. Arrows stay locked to the squares through flips and resizes, with an eval bar and optional auto-play.",
    ["BloxChess"] = "FinWare chess helper for ChessBlox, the 3D board. Embedded LuaShark draws best moves as tagged arrows over the board (PICK, BEST, ALT, NEAR, WORSE, RISKY), with an eval bar and optional auto-play.",
    ["Minesweeper.Duels"] = "FinWare ESP and automation for Minesweeper Duels, your own board only: mines ESP, safe-tile highlights, and auto flag, open and unflag.",
    ["WordConnect"] = "FinWare answer-list solver for Word Connect. Rebuilds the legal tile path for every word and submits them at a paced, humanized rate, with an on-screen overlay of what is left.",
    ["FindTheAnomaly"] = "FinWare anomaly radar for Find The Anomaly. Reads the tells already replicated on each passenger and flags the odd one out, no scanner charges spent. Early build, 55 identifiers, misses possible.",
    ["StayAlive"] = "FinWare survival helper for Stay-Alive. Player ESP, a live radar map, Bon tracker, and assists for the Bon hunt.",
    ["Chess"] = "FinWare chess helper for Chess. Powered by embedded LuaShark. Best moves, engine arrows, threat highlights, eval bar, opening label, and optional auto-play.",
    ["ChessLeague"] = "FinWare chess helper for Chess League. Powered by embedded LuaShark. Best moves, engine arrows, threat highlights, eval bar, opening label, optional auto-play, puzzle solver, and bot-game support.",
    ["ChessClub"] = "FinWare chess helper for Chess Club. Powered by embedded LuaShark, working in both the 2D and 3D boards. Best moves, engine arrows, threat warnings, eval bar, and optional auto-play.",
}
-- small genre glyph before each card title. BloxChess gets the trophy:
-- it is the most run script by a wide margin, so it reads as the pick
local GAME_ICONS = {
    ["BloxChess"] = "trophy",
    ["Chess.Duels"] = "crown",
    ["RoChess"] = "crown",
    ["ChessBattle"] = "crown",
    ["Checkmate"] = "crown",
    ["Chess"] = "crown",
    ["ChessLeague"] = "crown",
    ["ChessClub"] = "crown",
    ["Minesweeper.Duels"] = "flag",
    ["WordConnect"] = "text",
    ["FindTheAnomaly"] = "eye",
    ["StayAlive"] = "moon",
}
-- per-game tint sampled from each tile's dominant saturated color,
-- lightened so it stays readable on the bright blue card base
local GAME_COLORS = {
    ["BloxChess"] = Color3.fromRGB(138, 171, 224),
    ["Chess.Duels"] = Color3.fromRGB(186, 201, 218),
    ["RoChess"] = Color3.fromRGB(145, 170, 213),
    ["FindTheAnomaly"] = Color3.fromRGB(190, 155, 158),
    ["ChessBattle"] = Color3.fromRGB(230, 200, 165),
    ["Checkmate"] = Color3.fromRGB(128, 184, 221),
    ["StayAlive"] = Color3.fromRGB(185, 185, 185),
    ["Minesweeper.Duels"] = Color3.fromRGB(194, 223, 190),
    ["WordConnect"] = Color3.fromRGB(185, 215, 130),
    ["Chess"] = Color3.fromRGB(168, 178, 223),
    ["ChessLeague"] = Color3.fromRGB(196, 158, 128),
    ["ChessClub"] = Color3.fromRGB(224, 179, 102),
}
local function currentGame()
    local ok, name = pcall(function() return PLACE_GAMES[game.PlaceId] end)
    if ok and type(name) == "string" then return name end
    return ""
end

-- ============ helpers ============
local function hwid()
    local ok, id = pcall(function() return RbxAnalytics:GetClientId() end)
    if ok and type(id) == "string" and id ~= "" then return id end
    return "unknown"
end

local function savedHwid()
    if gethwid then
        local ok, id = pcall(gethwid)
        if ok and id then return tostring(id) end
    end
    return "nohwid"
end

local function executorInfo()
    local name, version = "unknown", "unknown"
    if type(identifyexecutor) == "function" then
        local ok, a, b = pcall(identifyexecutor)
        if ok then
            if type(a) == "table" then
                name = tostring(a.name or a.Name or name)
                version = tostring(a.version or a.Version or version)
            else
                if type(a) == "string" and a ~= "" then name = a end
                if type(b) == "string" and b ~= "" then version = b end
            end
        end
    end
    if name == "unknown" and type(getexecutorname) == "function" then
        local ok, a = pcall(getexecutorname)
        if ok and type(a) == "string" and a ~= "" then name = a end
    end
    return name, version
end

local function playerInfo()
    local ok, player = pcall(function() return LocalPlayer end)
    if ok and player then
        local okName, name = pcall(function() return player.Name end)
        local okId, id = pcall(function() return player.UserId end)
        local okJob, job = pcall(function() return game.JobId end)
        if okName and type(name) == "string" and name ~= "" then
            return name, tostring(okId and id or "unknown"),
                (okJob and type(job) == "string" and job ~= "") and job or "unknown"
        end
    end
    return "unknown", "unknown", "unknown"
end

local EXEC_NAME, EXEC_VERSION = executorInfo()
local USER_NAME, USER_ID, JOB_ID = playerInfo()

local function getJSON(url)
    local ok, data = pcall(function()
        return Http:JSONDecode(game:HttpGet(url))
    end)
    if ok and type(data) == "table" then return data end
    return nil
end

local function validate(key)
    local url = VALIDATE_URL
        .. "?key=" .. Http:UrlEncode(tostring(key or ""))
        .. "&hwid=" .. Http:UrlEncode(hwid())
    -- HttpGet can hang forever on some executors; race it so the submit
    -- latch always comes back
    local data, done = nil, false
    task.spawn(function()
        data = getJSON(url)
        done = true
    end)
    local deadline = os.clock() + 15
    while not done and os.clock() < deadline do
        task.wait(0.1)
    end
    if not done or not data then return false, MESSAGES.retry end
    if data.ok then return true, nil, data end
    return false, MESSAGES[string.lower(tostring(data.reason or ""))] or MESSAGES["invalid key"]
end

-- Aegis hands back the absolute expiry in unix seconds, 0 for a lifetime key.
-- Stash it in getgenv so the UI clock has a real time before the loader mints;
-- the loader writes the same value again on dispatch.
local function rememberExpiry(source)
    if type(source) ~= "table" then return end
    local n = tonumber(source.keyExpires) or tonumber(source.expires)
    if not n then return end
    if n > 1e12 then n = math.floor(n / 1000) end
    genv.FinWareKeyExpiry = n
end

local function expiryLabel(source)
    if type(source) ~= "table" then return nil end
    local n = tonumber(source.keyExpires) or tonumber(source.expires)
    if not n then return nil end
    if n > 1e12 then n = math.floor(n / 1000) end
    if n <= 0 then return "Key Valid - lifetime" end
    local left = n - os.time()
    if left <= 0 then return "Key Valid - expired" end
    local d = math.floor(left / 86400)
    local h = math.floor((left % 86400) / 3600)
    local m = math.floor((left % 3600) / 60)
    if d > 0 then return string.format("Key Valid - %dd %dh left", d, h) end
    if h > 0 then return string.format("Key Valid - %dh %dm left", h, m) end
    return string.format("Key Valid - %dm left", math.max(1, m))
end

local function runLinkedLoaders()
    if #LINKED_LOADERS == 0 then return false end
    for _, url in ipairs(LINKED_LOADERS) do
        task.spawn(function()
            local ok, fn, why = pcall(function()
                return loadstring(game:HttpGet(url))
            end)
            if ok and type(fn) == "function" then
                pcall(fn)
            else
                warn("[FinWare] loader failed: " .. tostring(why or fn))
            end
        end)
    end
    return true
end


-- The delivery session cannot start without a load token, so a transient gate
-- failure here has to be retried before the loader mints, otherwise a client
-- that can reach Aegis gets told "run the key system first".
local KEYEVENT_ATTEMPTS = 3
local KEYEVENT_WAIT = 2

local function keyEvent(kind)
    if not request then return end
    task.spawn(function()
        -- Primary first, then backup. A definitive answer (e.g. invalid key)
        -- stops the loop; transport failures and worker errors fall through
        -- to the next host. loadTokens are HMAC'd per account, so the winning
        -- host is latched in genv for the loader's /get, /beat and /report.
        for _, route in ipairs({ { PRIMARY_WORKER_URL, 2 }, { BACKUP_WORKER_URL, KEYEVENT_ATTEMPTS } }) do
            local host = route[1]
            for _ = 1, route[2] do
                local token, gotData, definitive = nil, nil, false
                pcall(function()
                    local res = request({
                        Url = host .. "/keyevent",
                        Method = "POST",
                        Headers = {["Content-Type"] = "application/json"},
                        Body = Http:JSONEncode({
                            key = genv.Key or "",
                            game = currentGame(),
                            hwid = hwid(),
                            user = USER_NAME,
                            userid = USER_ID,
                            executor = EXEC_NAME,
                            execver = EXEC_VERSION,
                            job = JOB_ID,
                            event = kind
                        })
                    })
                    if type(res) == "table" and type(res.Body) == "string" then
                        local ok, data = pcall(function() return Http:JSONDecode(res.Body) end)
                        if ok and type(data) == "table" then
                            gotData = data
                            if type(data.loadToken) == "string" then
                                token = data.loadToken
                            elseif data.code ~= "SEC_GATE_UNAVAILABLE"
                                and data.code ~= "WORKER_ERROR"
                                and data.code ~= "CFG_MISCONFIG" then
                                definitive = true
                            end
                        end
                    end
                end)
                if token then
                    genv.FINWARE_LOAD_TOKEN = token
                    genv.FINWARE_WORKER_URL = host
                    WORKER_URL = host
                    if gotData then rememberExpiry(gotData) end
                    return
                end
                if definitive then return end
                task.wait(KEYEVENT_WAIT)
            end
        end
    end)
end

-- One script published and handed off in the same tick can mint before the
-- keyevent reply lands. Wait briefly for this run's load token; use genv
-- directly because the loader's token getter is a local inside the embedded
-- loader and is not visible here.
local HANDSHAKE_WAIT = 15 -- must outlast primary attempts + backup fallthrough; returns the moment a token lands

local function awaitHandshake()
    if genv.FINWARE_LOAD_TOKEN then return true end
    local deadline = os.clock() + HANDSHAKE_WAIT
    while not genv.FINWARE_LOAD_TOKEN and os.clock() < deadline do
        task.wait(0.1)
    end
    return genv.FINWARE_LOAD_TOKEN ~= nil
end

local function publish(key, kind)
    if genv.FINWARE_GATE_PUBLISHED then return end
    genv.FINWARE_GATE_PUBLISHED = true
    genv.Key = key
    genv.SCRIPT_KEY = key
    genv.FINWARE_AUTHED = true
    keyEvent(kind or "validated")
end

math.randomseed(os.time())

local KEY_FOLDER = "RUI"
local keyFileName = KEY_FOLDER .. "/key.txt"

local function readSavedKey()
    if not isfile or not readfile then return nil end
    local ok, raw = pcall(function()
        if not isfile(keyFileName) then return nil end
        return readfile(keyFileName)
    end)
    if not ok or not raw then return nil end
    local key, saved = tostring(raw):match("^(.-)|(.*)$")
    if not key or key == "" or saved ~= savedHwid() then return nil end
    return key
end

local function writeSavedKey(key)
    if not writefile then return end
    pcall(function()
        if isfolder and not isfolder(KEY_FOLDER) then makefolder(KEY_FOLDER) end
        writefile(keyFileName, key .. "|" .. savedHwid())
    end)
end

local autoSubmitFile = KEY_FOLDER .. "/autosubmit.txt"

local function readAutoSubmit()
    if not isfile or not readfile then return false end
    local ok, raw = pcall(function()
        if not isfile(autoSubmitFile) then return false end
        return readfile(autoSubmitFile)
    end)
    return ok and tostring(raw):find("1", 1, true) ~= nil
end

local function writeAutoSubmit(on)
    if not writefile then return end
    pcall(function()
        if isfolder and not isfolder(KEY_FOLDER) then makefolder(KEY_FOLDER) end
        writefile(autoSubmitFile, on and "1" or "0")
    end)
end

-- ============ theme + ui helpers ============
local Theme = {
    Background = Color3.fromRGB(10, 17, 29),
    Container = Color3.fromRGB(17, 28, 46),
    Section = Color3.fromRGB(13, 22, 37),
    Border = Color3.fromRGB(34, 48, 74),
    Accent = Color3.fromRGB(59, 130, 246),
    Text = Color3.fromRGB(238, 244, 255),
    SubText = Color3.fromRGB(155, 176, 207),
    Hover = Color3.fromRGB(22, 36, 58),
    Click = Color3.fromRGB(12, 21, 36),
    Success = Color3.fromRGB(56, 211, 159),
    Error = Color3.fromRGB(255, 92, 122),
    OnAccent = Color3.fromRGB(255, 255, 255),
}

local LOGO_ID = "rbxassetid://135129405125661"
local AEGIS_LOGO_ID = "rbxassetid://85979028435693"
local DISCORD_BANNER = "rbxassetid://108918879770230"
local COBALT = Color3.fromRGB(47, 107, 255)

local ICONS = {
    key = "rbxassetid://96510194465420",
    copy = "rbxassetid://78979572434545",
    logout = "rbxassetid://84895399304975",
    arrowRight = "rbxassetid://113692007244654",
    discord = "rbxassetid://127255077587058",
    success = "rbxassetid://93202927221730",
    error = "rbxassetid://76821953846248",
    home = "rbxassetid://98755624629571",
    gamepad = "rbxassetid://92483947987410",
    info = "rbxassetid://124560466474914",
    badgeCheck = "rbxassetid://76078495178149",
    crown = "rbxassetid://127843403295538",
    trophy = "rbxassetid://131545003268773",
    flag = "rbxassetid://78183383236196",
    text = "rbxassetid://133543553793564",
    eye = "rbxassetid://100033680381365",
    moon = "rbxassetid://83380517901735",
    aegis = "rbxassetid://85979028435693",
    book = "rbxassetid://125383279695672",
    globe = "rbxassetid://114238209622913",
    clipboard = "rbxassetid://89601995828423",
}

-- ImageLabels cannot render https CDN URLs (blank hero on the game dialog):
-- download http art once, write it via the executor asset bridge, and swap
-- the table entries for local custom assets before any card/dialog reads
-- them. Entries that cannot resolve drop to nil so the designed fallbacks
-- (tile -> logo, hero -> tile/banner) apply instead of a blank frame.
genv.FINWARE_ART_PENDING = genv.FINWARE_ART_PENDING or {}
local function resolveHttpArt(tbl, suffix)
    -- fully async: spawns downloads and returns at once so gate startup
    -- never waits on the network. unresolved entries stay nil (logo
    -- fallback); card tiles registered in FINWARE_ART_PENDING get their
    -- image patched in when the download lands. cached PNGs skip the
    -- download, and the PNG magic check keeps an HTML error page out
    local pending = {}
    for name, url in pairs(tbl) do
        if type(url) == "string" and url:sub(1, 4) == "http" then
            tbl[name] = nil
            local state = { done = false }
            table.insert(pending, state)
            local entryName, entryUrl = name, url
            task.spawn(function()
                pcall(function()
                    if not (writefile and getcustomasset and game.HttpGet) then return end
                    local dir = "FinWareArt"
                    if makefolder and not (isfolder and isfolder(dir)) then pcall(makefolder, dir) end
                    local path = dir .. "/" .. tostring(entryName) .. suffix .. ".png"
                    local data = nil
                    if isfile and isfile(path) and readfile then
                        local ok, old = pcall(readfile, path)
                        if ok and type(old) == "string" and #old > 1000 and old:sub(2, 4) == "PNG" then
                            data = old
                        end
                    end
                    if not data then
                        local raw = game:HttpGet(entryUrl)
                        if type(raw) == "string" and #raw > 1000 and raw:sub(2, 4) == "PNG" then
                            writefile(path, raw)
                            data = raw
                        end
                    end
                    if data then
                        local asset = getcustomasset(path)
                        if type(asset) == "string" and asset ~= "" then
                            tbl[entryName] = asset
                            for _, e in ipairs(genv.FINWARE_ART_PENDING) do
                                if e.Name == entryName and e.Label.Parent then
                                    e.Label.Image = asset
                                end
                            end
                        end
                    end
                end)
                state.done = true
            end)
        end
    end
end
resolveHttpArt(GAME_IMAGES, "Tile")
resolveHttpArt(GAME_HEROES, "Hero")
for name, hero in pairs(GAME_HEROES) do
    if hero == nil and GAME_IMAGES[name] then GAME_HEROES[name] = GAME_IMAGES[name] end
end

-- boot preload: warm every image and icon the gate uses so switching
-- tabs (or opening a game dialog) never pops in unloaded art. runs in
-- the background; the gate opens immediately either way
task.spawn(function()
    local ids, seen = {}, {}
    local function add(id)
        if type(id) == "string" and id ~= "" and not seen[id] then
            seen[id] = true
            table.insert(ids, id)
        end
    end
    add(LOGO_ID)
    add(AEGIS_LOGO_ID)
    add(DISCORD_BANNER)
    for _, id in pairs(GAME_IMAGES) do add(id) end
    for _, id in pairs(GAME_HEROES) do add(id) end
    for _, id in pairs(ICONS) do add(id) end
    if #ids > 0 then
        pcall(function()
            game:GetService("ContentProvider"):PreloadAsync(ids)
        end)
    end
end)

local function getParent()
    if gethui then
        local ok, hui = pcall(gethui)
        if ok and hui then return hui end
    end
    local ok, playerGui = pcall(function() return LocalPlayer:WaitForChild("PlayerGui") end)
    if ok and playerGui then return playerGui end
    return game:GetService("CoreGui")
end

local function mk(class, props)
    local inst = Instance.new(class)
    for k, v in pairs(props or {}) do
        inst[k] = v
    end
    return inst
end

local function tween(inst, props, time, style, direction)
    local info = TweenInfo.new(time or 0.2, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out)
    local t = TweenService:Create(inst, info, props)
    t:Play()
    return t
end

local function makeIcon(parent, name, size, color, props)
    local img = mk("ImageLabel", {
        Parent = parent,
        BackgroundTransparency = 1,
        Image = ICONS[name] or "",
        ImageColor3 = color or Theme.SubText,
        Size = UDim2.new(0, size, 0, size),
        ImageTransparency = 0.1,
    })
    for k, v in pairs(props or {}) do img[k] = v end
    return img
end

local function copyToClipboard(text)
    if setclipboard then
        local ok = pcall(setclipboard, text)
        if ok then return true end
    end
    return false
end


local function systemToast(title, text, duration)
    pcall(function()
        StarterGui:SetCore("SendNotification", {
            Title = title,
            Text = text,
            Duration = duration or 3
        })
    end)
end

-- ============ native gate ============
local gui = mk("ScreenGui", {
    Name = "FinWareGate",
    IgnoreGuiInset = true,
    ResetOnSpawn = false,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    Parent = getParent(),
})
genv.FINWARE_GATE_GUI = gui

local overlay = mk("Frame", {
    Parent = gui,
    Size = UDim2.new(1, 0, 1, 0),
    BackgroundColor3 = Color3.new(0, 0, 0),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    Active = true,
    ZIndex = 60,
})

local CARD_W, CARD_H = 560, 360
local PAD = 20

-- starts full-size and hidden: the intro is a fade + slide only
local card = mk("CanvasGroup", {
    Parent = overlay,
    Size = UDim2.new(0, CARD_W, 0, CARD_H),
    Position = UDim2.new(0.5, 0, 0.5, 26),
    AnchorPoint = Vector2.new(0.5, 0.5),
    BackgroundColor3 = Color3.fromRGB(24, 40, 72),
    BorderSizePixel = 0,
    GroupTransparency = 1,
    ClipsDescendants = true,
})
mk("UICorner", { Parent = card, CornerRadius = UDim.new(0, 16) })
local cardStroke = mk("UIStroke", {
    Parent = card,
    Thickness = 1,
    Color = Color3.fromRGB(93, 124, 168),
    Transparency = 1,
})

-- logo-toned wash: tile blue at the top melting to deep navy at the bottom
mk("UIGradient", {
    Parent = card,
    Rotation = 90,
    Color = ColorSequence.new({
        ColorSequenceKeypoint.new(0, Color3.fromRGB(255, 255, 255)),
        ColorSequenceKeypoint.new(0.55, Color3.fromRGB(158, 168, 199)),
        ColorSequenceKeypoint.new(1, Color3.fromRGB(97, 107, 135)),
    }),
})

-- small screens get the same card scaled down so it never hangs off the edge
local fitViewport = (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize) or Vector2.new(1920, 1080)
local fitScale = math.min(1, (fitViewport.X - 24) / CARD_W, (fitViewport.Y - 24) / CARD_H)
if fitScale < 1 then
    local cardScale = mk("UIScale", { Parent = card })
    cardScale.Scale = fitScale
end

local body = mk("CanvasGroup", {
    Parent = card,
    Size = UDim2.new(1, 0, 1, 0),
    BackgroundTransparency = 1,
    GroupTransparency = 1,
    Visible = false,
})

-- dot texture over the wash, under all content: perfectly aligned grid at
-- rest, faint concentric rings, per-dot blue shades. the ripple spreads
-- from the center and only breathes size and glow through the dots;
-- positions never move
local dotLo = Color3.fromRGB(118, 158, 208)
local dotHi = Color3.fromRGB(185, 215, 245)
local dotRim = Color3.fromRGB(177, 226, 248)
local dots = {}
for y = 10, 360, 20 do
    for x = 10, 560, 20 do
        local dist = math.sqrt((x - 280) ^ 2 + (y - 180) ^ 2)
        local ring = 0.5 + 0.5 * math.sin(dist * 0.11)
        local baseSz = 2.1 + math.random() * 1.1
        local shade = math.clamp(ring * 0.35 + math.random() * 0.65, 0, 1)
        local baseColor = dotLo:Lerp(dotHi, shade)
        local dot = mk("Frame", {
            Parent = body,
            Position = UDim2.new(0, x - baseSz / 2, 0, y - baseSz / 2),
            Size = UDim2.new(0, baseSz, 0, baseSz),
            BackgroundColor3 = baseColor,
            BackgroundTransparency = 0.94 - ring * 0.06,
            BorderSizePixel = 0,
        })
        mk("UICorner", { Parent = dot, CornerRadius = UDim.new(1, 0) })
        table.insert(dots, { Frame = dot, X = x, Y = y, D = dist + math.random() * 70, BaseSz = baseSz, Ring = ring, Color = baseColor })
    end
end
local dotClock = os.clock()
local dotConn
dotConn = game:GetService("RunService").RenderStepped:Connect(function()
    if not body.Parent then
        dotConn:Disconnect()
        return
    end
    local now = os.clock()
    if now - dotClock < 1 / 30 then return end
    dotClock = now
    local front = ((now % 5) / 5) * 620 - 90
    for _, dot in ipairs(dots) do
        local off = (dot.D - front) / 110
        local crest = 0
        if off > -1 and off < 1 then
            crest = 0.5 + 0.5 * math.cos(math.pi * off)
        end
        local sz = dot.BaseSz + 1.5 * crest
        dot.Frame.Size = UDim2.new(0, sz, 0, sz)
        dot.Frame.Position = UDim2.new(0, dot.X - sz / 2, 0, dot.Y - sz / 2)
        dot.Frame.BackgroundTransparency = 0.965 - dot.Ring * 0.035 - 0.22 * crest
        dot.Frame.BackgroundColor3 = dot.Color:Lerp(dotRim, crest * 0.7)
    end
end)
-- inset hairline frame, the panel edge product sites use
local insetFrame = mk("Frame", {
    Parent = body,
    Position = UDim2.new(0, 10, 0, 10),
    Size = UDim2.new(1, -20, 1, -20),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
})
mk("UIStroke", {
    Parent = insetFrame,
    Thickness = 1,
    Color = Theme.Border,
    Transparency = 0.7,
})

-- terminal chrome: traffic dots + session title over a hairline
local titleBar = mk("Frame", {
    Parent = body,
    Position = UDim2.new(0, 0, 0, 0),
    Size = UDim2.new(1, 0, 0, 30),
    BackgroundColor3 = Theme.Section,
    BackgroundTransparency = 0.35,
    BorderSizePixel = 0,
})
local titleBarLine = mk("Frame", {
    Parent = body,
    Position = UDim2.new(0, 0, 0, 30),
    Size = UDim2.new(1, 0, 0, 1),
    BackgroundColor3 = Theme.Border,
    BackgroundTransparency = 0.5,
    BorderSizePixel = 0,
})
for i, dotColor in ipairs({ Color3.fromRGB(255, 95, 87), Color3.fromRGB(254, 188, 46), Color3.fromRGB(40, 200, 64) }) do
    local trafficDot = mk("Frame", {
        Parent = titleBar,
        Position = UDim2.new(0, 14 + (i - 1) * 16, 0, 10),
        Size = UDim2.new(0, 10, 0, 10),
        BackgroundColor3 = dotColor,
        BackgroundTransparency = 0.15,
        BorderSizePixel = 0,
    })
    mk("UICorner", { Parent = trafficDot, CornerRadius = UDim.new(1, 0) })
end
local sessionTitle = mk("TextLabel", {
    Parent = titleBar,
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.new(0.5, 0, 0.5, 0),
    Size = UDim2.new(0, 300, 0, 16),
    BackgroundTransparency = 1,
    Text = "finware@keys: ~/gate",
    Font = Enum.Font.Code,
    TextSize = 11,
    TextColor3 = Theme.SubText,
    TextXAlignment = Enum.TextXAlignment.Center,
})

-- sidebar: mark, wordmark, tab buttons. content pages sit right of it,
-- the key entry is pinned in the footer below both
local sidePanel = mk("Frame", {
    Parent = body,
    Position = UDim2.new(0, 0, 0, 30),
    Size = UDim2.new(0, 118, 1, -30),
    BackgroundColor3 = Theme.Section,
    BackgroundTransparency = 0.3,
    BorderSizePixel = 0,
})
local sideDivider = mk("Frame", {
    Parent = body,
    Position = UDim2.new(0, 118, 0, 30),
    Size = UDim2.new(0, 1, 1, -30),
    BackgroundColor3 = Theme.Border,
    BorderSizePixel = 0,
})

-- title + discord branding lives in the sidebar now
local logo = mk("ImageLabel", {
    Parent = body,
    AnchorPoint = Vector2.new(0.5, 0),
    Size = UDim2.new(0, 56, 0, 56),
    Position = UDim2.new(0, 59, 0, 42),
    BackgroundTransparency = 1,
    Image = LOGO_ID,
    ImageTransparency = 0,
})
mk("UICorner", { Parent = logo, CornerRadius = UDim.new(0, 16) })
local title = mk("TextLabel", {
    Parent = body,
    AnchorPoint = Vector2.new(0.5, 0),
    Size = UDim2.new(0, 110, 0, 24),
    Position = UDim2.new(0, 59, 0, 102),
    BackgroundTransparency = 1,
    Text = "FinWare",
    Font = Enum.Font.GothamBold,
    TextSize = 18,
    TextColor3 = Theme.Text,
    TextXAlignment = Enum.TextXAlignment.Center,
})
local provideLbl = mk("TextLabel", {
    Parent = body,
    AnchorPoint = Vector2.new(0.5, 0),
    Size = UDim2.new(0, 110, 0, 14),
    Position = UDim2.new(0, 59, 0, 126),
    BackgroundTransparency = 1,
    Text = "Key System",
    Font = Enum.Font.GothamMedium,
    TextSize = 10,
    TextColor3 = Theme.SubText,
    TextXAlignment = Enum.TextXAlignment.Center,
})

-- content pages: welcome / games / discord / about, one visible at a time
local function makePage()
    return mk("CanvasGroup", {
        Parent = body,
        Position = UDim2.new(0, 118, 0, 30),
        Size = UDim2.new(1, -118, 1, -30),
        BackgroundTransparency = 1,
        GroupTransparency = 1,
        Visible = false,
    })
end
local welcomePage = makePage()
local gamesPage = makePage()
local discordPage = makePage()
local aboutPage = makePage()
local aegisPage = makePage()

-- service status: stacked under the welcome header row, probes as before
local serviceBox = mk("Frame", {
    Parent = welcomePage,
    Position = UDim2.new(0, 302, 0, 34),
    Size = UDim2.new(0, 120, 0, 56),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
})
mk("TextLabel", {
    Parent = serviceBox,
    Position = UDim2.new(0, 64, 0, 0),
    Size = UDim2.new(0, 52, 0, 14),
    BackgroundTransparency = 1,
    Text = "Service",
    Font = Enum.Font.Code,
    TextSize = 9,
    TextColor3 = Theme.SubText,
    TextXAlignment = Enum.TextXAlignment.Left,
})
local function serviceRow(label, y)
    local dot = mk("Frame", {
        Parent = serviceBox,
        Position = UDim2.new(0, 64, 0, y + 4),
        Size = UDim2.new(0, 6, 0, 6),
        BackgroundColor3 = Color3.fromRGB(120, 130, 145),
        BorderSizePixel = 0,
    })
    mk("UICorner", { Parent = dot, CornerRadius = UDim.new(1, 0) })
    mk("TextLabel", {
        Parent = serviceBox,
        Position = UDim2.new(0, 74, 0, y),
        Size = UDim2.new(0, 46, 0, 14),
        BackgroundTransparency = 1,
        Text = label,
        Font = Enum.Font.Code,
        TextSize = 11,
        TextColor3 = Theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
    })
    return dot
end
local mainDot = serviceRow("Main", 18)
local backupDot = serviceRow("Backup", 38)
local function probeWorker(host, dot)
    task.spawn(function()
        local up = false
        if request then
            local ok, res = pcall(function()
                return request({ Url = host .. "/health", Method = "GET" })
            end)
            if ok and type(res) == "table" then
                local code = tonumber(res.StatusCode)
                up = code == 200
            end
        end
        dot.BackgroundColor3 = up and Color3.fromRGB(40, 200, 64) or Color3.fromRGB(255, 95, 87)
    end)
end
probeWorker(PRIMARY_WORKER_URL, mainDot)
probeWorker(BACKUP_WORKER_URL, backupDot)

-- welcome: lockup, one-liner, chips, rotating note at the bottom
-- soft accent haze behind the lockup, same plate the window shadow uses
local gameCount = 0
do
    local seen = {}
    for _, gameName in pairs(PLACE_GAMES) do
        if not seen[gameName] then seen[gameName] = true; gameCount += 1 end
    end
end
local welcomeEyebrow = mk("TextLabel", {
    Parent = welcomePage,
    Position = UDim2.new(0, 28, 0, 36),
    Size = UDim2.new(0, 300, 0, 16),
    BackgroundTransparency = 1,
    Text = "finware@keys:~$",
    Font = Enum.Font.Code,
    TextSize = 12,
    TextColor3 = Theme.Accent,
    TextXAlignment = Enum.TextXAlignment.Left,
})
local promptCursor = mk("TextLabel", {
    Parent = welcomePage,
    Position = UDim2.new(0, 140, 0, 36),
    Size = UDim2.new(0, 12, 0, 16),
    BackgroundTransparency = 1,
    Text = "_",
    Font = Enum.Font.Code,
    TextSize = 12,
    TextColor3 = Theme.Accent,
    TextXAlignment = Enum.TextXAlignment.Left,
})
task.spawn(function()
    while promptCursor.Parent do
        promptCursor.TextTransparency = 1
        task.wait(0.55)
        if not promptCursor.Parent then break end
        promptCursor.TextTransparency = 0
        task.wait(0.55)
    end
end)
local welcomeTitle = mk("TextLabel", {
    Parent = welcomePage,
    AnchorPoint = Vector2.new(0, 0),
    Position = UDim2.new(0, 28, 0, 68),
    Size = UDim2.new(0, 252, 0, 34),
    BackgroundTransparency = 1,
    Text = "<b>FinWare</b> <font color=\"#3B82F6\">Gate</font>",
    Font = Enum.Font.GothamBold,
    TextSize = 25,
    TextColor3 = Theme.Text,
    TextXAlignment = Enum.TextXAlignment.Left,
    RichText = true,
})
-- title glitch: every few seconds the wordmark corrupts for a beat.
-- glyphs shuffle through junk chars and resolve left to right, with a
-- hard 1px jitter while it is broken. pool avoids < > & so the
-- RichText rebuild below cannot break its own tags
local TITLE_PLAIN = "<b>FinWare</b> <font color=\"#3B82F6\">Gate</font>"
local GLITCH_CHARS = "!-_/[]{}=+*^?#%@01|~"
local function glitchText(progress)
    local phrase = "FinWare Gate"
    local out = ""
    for i = 1, #phrase do
        local ch = string.sub(phrase, i, i)
        if ch == " " or (i - 1) / #phrase < progress then
            out = out .. ch
        else
            local idx = math.random(#GLITCH_CHARS)
            out = out .. string.sub(GLITCH_CHARS, idx, idx)
        end
    end
    local split = string.find(out, " ", 1, true)
    return "<b>" .. string.sub(out, 1, split - 1) .. "</b> <font color=\"#3B82F6\">" .. string.sub(out, split + 1) .. "</font>"
end
task.spawn(function()
    while welcomeTitle.Parent do
        task.wait(3 + math.random() * 3)
        if not welcomeTitle.Parent then break end
        local glitchStart = os.clock()
        while welcomeTitle.Parent and os.clock() - glitchStart < 0.55 do
            local t = (os.clock() - glitchStart) / 0.55
            welcomeTitle.Text = glitchText(t * t)
            welcomeTitle.Position = UDim2.new(0, 28 + math.random(-1, 1), 0, 68 + math.random(-1, 1))
            task.wait(0.045)
        end
        if welcomeTitle.Parent then
            welcomeTitle.Text = TITLE_PLAIN
            welcomeTitle.Position = UDim2.new(0, 28, 0, 68)
        end
    end
end)
local welcomeSub = mk("TextLabel", {
    Parent = welcomePage,
    AnchorPoint = Vector2.new(0, 0),
    Position = UDim2.new(0, 28, 0, 108),
    Size = UDim2.new(0, 370, 0, 36),
    BackgroundTransparency = 1,
    Text = "one key unlocks every supported game on this device. paste yours below, or grab one through the ad gate.",
    Font = Enum.Font.Code,
    TextSize = 12,
    TextColor3 = Theme.SubText,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextWrapped = true,
})
local logPanel = mk("Frame", {
    Parent = welcomePage,
    Position = UDim2.new(0, 28, 0, 152),
    Size = UDim2.new(0, 386, 0, 54),
    BackgroundColor3 = Theme.Section,
    BackgroundTransparency = 0.35,
    BorderSizePixel = 0,
})
mk("UICorner", { Parent = logPanel, CornerRadius = UDim.new(0, 8) })
local statsLine = mk("TextLabel", {
    Parent = logPanel,
    Position = UDim2.new(0, 12, 0, 8),
    Size = UDim2.new(0, 362, 0, 14),
    BackgroundTransparency = 1,
    Text = "> " .. gameCount .. " games supported · updates in discord",
    Font = Enum.Font.Code,
    TextSize = 11,
    TextColor3 = Theme.SubText,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextTruncate = Enum.TextTruncate.AtEnd,
})
local note = mk("TextLabel", {
    Parent = welcomePage,
    AnchorPoint = Vector2.new(0, 0),
    Position = UDim2.new(0, 28, 0, 296),
    Size = UDim2.new(0, 370, 0, 14),
    BackgroundTransparency = 1,
    Text = NOTES[math.random(#NOTES)],
    Font = Enum.Font.Code,
    TextSize = 11,
    TextColor3 = Theme.SubText,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextTruncate = Enum.TextTruncate.AtEnd,
})

-- supported games: scrolling list off the same registry the loader uses,
-- so this page can never drift from what actually unlocks
local gamesList = mk("ScrollingFrame", {
    Parent = gamesPage,
    Position = UDim2.new(0, 20, 0, 12),
    Size = UDim2.new(1, -40, 1, -24),
    BackgroundTransparency = 1,
    ScrollBarThickness = 3,
    ScrollBarImageColor3 = Theme.Accent,
    ScrollBarImageTransparency = 0.25,
    BorderSizePixel = 0,
    CanvasSize = UDim2.new(0, 0, 0, 0),
})
mk("UIPadding", { Parent = gamesList, PaddingRight = UDim.new(0, 8) })
local gamesLayout = mk("UIListLayout", {
    Parent = gamesList,
    SortOrder = Enum.SortOrder.LayoutOrder,
    FillDirection = Enum.FillDirection.Horizontal,
    Wraps = true,
    Padding = UDim.new(0, 10),
})
gamesLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
    gamesList.CanvasSize = UDim2.new(0, 0, 0, gamesLayout.AbsoluteContentSize.Y + 4)
end)
local submitGate
local setTab
local box
local gameDialogOpen = false
local lastDialogClose = -10
local placeIds = {}
for placeId, gameName in pairs(PLACE_GAMES) do
    table.insert(placeIds, { Id = placeId, Name = gameName })
end
-- grid order follows real usage (runs ranking), most used first.
-- unlisted games sort last, alphabetical among themselves
local GAME_RANK = {
    BloxChess = 1,
    ["Chess.Duels"] = 2,
    RoChess = 3,
    FindTheAnomaly = 4,
    ChessBattle = 5,
    Checkmate = 6,
    StayAlive = 7,
    ["Minesweeper.Duels"] = 8,
    WordConnect = 9,
    Chess = 10,
    ChessLeague = 11,
    ChessClub = 12,
}
table.sort(placeIds, function(a, b)
    local ra, rb = GAME_RANK[a.Name] or 99, GAME_RANK[b.Name] or 99
    if ra ~= rb then return ra < rb end
    if a.Name ~= b.Name then return a.Name < b.Name end
    local lobbyPref = { [104950695908342] = true }
    if lobbyPref[a.Id] ~= lobbyPref[b.Id] then return lobbyPref[a.Id] == true end
    return a.Id > b.Id
end)
do
    local seen, deduped = {}, {}
    for _, entry in ipairs(placeIds) do
        if not seen[entry.Name] then seen[entry.Name] = true; table.insert(deduped, entry) end
    end
    placeIds = deduped
end

-- game dialog: hero, title, description, one action. load runs the normal
-- validated handoff when you are already on the game; copy name otherwise
-- (destinations refuse third-party teleports). empty box lands on Gate
local function openGameDialog(entry)
    if gameDialogOpen then return end
    gameDialogOpen = true
    gamesList.ScrollingEnabled = false
    local isCurrent = entry.Id == game.PlaceId
    local dim = mk("Frame", {
        Parent = card,
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundColor3 = Color3.fromRGB(0, 0, 0),
        BackgroundTransparency = 0.45,
        BorderSizePixel = 0,
        Active = true,
        ZIndex = 300,
    })
    local dialog = mk("CanvasGroup", {
        Parent = dim,
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0.5, 14),
        Size = UDim2.new(0, 380, 0, 300),
        BackgroundColor3 = Theme.Background,
        BorderSizePixel = 0,
        GroupTransparency = 1,
        ClipsDescendants = true,
        Active = true,
        ZIndex = 301,
    })
    mk("UICorner", { Parent = dialog, CornerRadius = UDim.new(0, 14) })
    mk("ImageLabel", {
        Parent = dialog,
        Size = UDim2.new(1, 0, 0, 130),
        BackgroundTransparency = 1,
        Image = GAME_HEROES[entry.Name] or GAME_IMAGES[entry.Name] or DISCORD_BANNER,
        ScaleType = Enum.ScaleType.Crop,
    })
    mk("TextLabel", {
        Parent = dialog,
        Position = UDim2.new(0, 20, 0, 142),
        Size = UDim2.new(1, -64, 0, 24),
        BackgroundTransparency = 1,
        Text = GAME_TITLES[entry.Name] or entry.Name,
        Font = Enum.Font.GothamBold,
        TextSize = 20,
        TextColor3 = Theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    })
    mk("TextLabel", {
        Parent = dialog,
        Position = UDim2.new(0, 20, 0, 168),
        Size = UDim2.new(1, -40, 0, 14),
        BackgroundTransparency = 1,
        Text = "PlaceId " .. tostring(entry.Id),
        Font = Enum.Font.Code,
        TextSize = 11,
        TextColor3 = Theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
    })
    mk("TextLabel", {
        Parent = dialog,
        Position = UDim2.new(0, 20, 0, 190),
        Size = UDim2.new(1, -40, 0, 52),
        BackgroundTransparency = 1,
        Text = GAME_DESCS[entry.Name] or ("FinWare helper for " .. (GAME_TITLES[entry.Name] or entry.Name) .. ". One key unlocks it alongside every other supported game."),
        Font = Enum.Font.GothamMedium,
        TextSize = 12,
        TextColor3 = Theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        TextWrapped = true,
    })
    local actionBtn = mk("TextButton", {
        Parent = dialog,
        Position = UDim2.new(0, 20, 0, 250),
        Size = UDim2.new(1, -40, 0, 38),
        BackgroundColor3 = Theme.Accent,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
    })
    mk("UICorner", { Parent = actionBtn, CornerRadius = UDim.new(0, 9) })
    local actionRow = mk("Frame", { Parent = actionBtn, Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1 })
    mk("UIListLayout", {
        Parent = actionRow,
        FillDirection = Enum.FillDirection.Horizontal,
        VerticalAlignment = Enum.VerticalAlignment.Center,
        HorizontalAlignment = Enum.HorizontalAlignment.Center,
        Padding = UDim.new(0, 7),
    })
    makeIcon(actionRow, isCurrent and "arrowRight" or "copy", 15, Theme.OnAccent, { LayoutOrder = 1 })
    local actionLbl = mk("TextLabel", {
        Parent = actionRow,
        Size = UDim2.new(0, 0, 1, 0),
        AutomaticSize = Enum.AutomaticSize.X,
        BackgroundTransparency = 1,
        Text = isCurrent and "Load" or "Copy name",
        Font = Enum.Font.GothamBold,
        TextSize = 13,
        TextColor3 = Theme.OnAccent,
        TextXAlignment = Enum.TextXAlignment.Left,
        LayoutOrder = 2,
    })
    local closeBtn = mk("TextButton", {
        Parent = dialog,
        Position = UDim2.new(1, -44, 0, 8),
        Size = UDim2.new(0, 34, 0, 34),
        BackgroundColor3 = Theme.Section,
        BackgroundTransparency = 0.25,
        BorderSizePixel = 0,
        Text = "X",
        Font = Enum.Font.GothamBold,
        TextSize = 13,
        TextColor3 = Theme.Text,
        AutoButtonColor = false,
        ZIndex = 302,
    })
    mk("UICorner", { Parent = closeBtn, CornerRadius = UDim.new(0, 8) })

    local function closeDialog()
        gameDialogOpen = false
        lastDialogClose = os.clock()
        gamesList.ScrollingEnabled = true
        tween(dialog, { GroupTransparency = 1 }, 0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
        tween(dim, { BackgroundTransparency = 1 }, 0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
        task.delay(0.2, function()
            if dim.Parent then dim:Destroy() end
        end)
    end
    closeBtn.MouseButton1Click:Connect(closeDialog)
    dim.InputBegan:Connect(function(input)
        if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then return end
        local pos = input.Position
        local dp, ds = dialog.AbsolutePosition, dialog.AbsoluteSize
        if pos.X >= dp.X and pos.X <= dp.X + ds.X and pos.Y >= dp.Y and pos.Y <= dp.Y + ds.Y then return end
        closeDialog()
    end)
    actionBtn.MouseButton1Click:Connect(function()
        if isCurrent then
            closeDialog()
            lastDialogClose = -10
            setTab("Gate")
            if tostring(box.Text or ""):gsub("%s", "") ~= "" then
                task.defer(submitGate)
            else
                if manual.requestFocus then
                    manual.requestFocus()
                else
                    box:CaptureFocus()
                end
            end
        else
            -- no teleport: destinations refuse third-party teleports
            -- (773), so the button copies the game name instead
            local displayName = GAME_TITLES[entry.Name] or entry.Name
            if copyToClipboard(displayName) then
                actionLbl.Text = "Copied!"
            else
                actionLbl.Text = displayName
            end
        end
    end)

    tween(dialog, { GroupTransparency = 0 }, 0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
    tween(dialog, { Position = UDim2.new(0.5, 0, 0.5, 0) }, 0.25, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
end
for i, entry in ipairs(placeIds) do
    local cardBlue = Color3.fromRGB(32, 62, 115)
    local cardBlueHover = Color3.fromRGB(44, 82, 142)
    local card = mk("Frame", {
        Parent = gamesList,
        Size = UDim2.new(0, 192, 0, 160),
        BackgroundColor3 = cardBlue,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        LayoutOrder = i,
    })
    mk("UICorner", { Parent = card, CornerRadius = UDim.new(0, 10) })
    -- outline lives on its own frame further down, above the thumb
    local thumb = mk("ImageLabel", {
        Parent = card,
        Size = UDim2.new(1, 0, 0, 130),
        BackgroundTransparency = 1,
        Image = GAME_IMAGES[entry.Name] or LOGO_ID,
        ScaleType = Enum.ScaleType.Crop,
    })
    mk("UICorner", { Parent = thumb, CornerRadius = UDim.new(0, 10) })
    if not GAME_IMAGES[entry.Name] then
        table.insert(genv.FINWARE_ART_PENDING, { Label = thumb, Name = entry.Name })
    end
    local gameColor = GAME_COLORS[entry.Name] or Theme.Accent
    local gameColorHover = gameColor:Lerp(Color3.new(1, 1, 1), 0.25)
    local cardHoverTint = cardBlueHover:Lerp(gameColor, 0.3)
    -- rank chip, top left over the art, tinted from the tile
    local rank = GAME_RANK[entry.Name]
    if rank then
        local rankChip = mk("TextLabel", {
            Parent = card,
            Position = UDim2.new(0, 8, 0, 8),
            Size = UDim2.new(0, 30, 0, 20),
            BackgroundColor3 = Color3.fromRGB(0, 0, 0),
            BackgroundTransparency = 0.35,
            BorderSizePixel = 0,
            Text = "#" .. rank,
            Font = Enum.Font.GothamBold,
            TextSize = 11,
            TextColor3 = gameColor,
            TextXAlignment = Enum.TextXAlignment.Center,
            TextYAlignment = Enum.TextYAlignment.Center,
        })
        mk("UICorner", { Parent = rankChip, CornerRadius = UDim.new(1, 0) })
    end
    -- melt the thumb's bottom edge into the title area instead of a hard cut
    local thumbFade = mk("Frame", {
        Parent = card,
        Position = UDim2.new(0, 0, 0, 100),
        Size = UDim2.new(1, 0, 0, 30),
        BackgroundColor3 = cardBlue,
        BorderSizePixel = 0,
    })
    mk("UIGradient", {
        Parent = thumbFade,
        Rotation = 90,
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 1),
            NumberSequenceKeypoint.new(1, 0),
        }),
    })
    -- full outline on its own frame so the thumb cannot cover any edge
    local outline = mk("Frame", {
        Parent = card,
        Position = UDim2.new(0, 1, 0, 1),
        Size = UDim2.new(1, -2, 1, -2),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
    })
    mk("UICorner", { Parent = outline, CornerRadius = UDim.new(0, 9) })
    local cardStroke = mk("UIStroke", { Parent = outline, Thickness = 1, Color = Theme.Border, Transparency = 0.35 })
    -- hover gloss clipped to the rounded card shape, corners included
    local glossClip = mk("Frame", {
        Parent = card,
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ClipsDescendants = true,
    })
    mk("UICorner", { Parent = glossClip, CornerRadius = UDim.new(0, 10) })
    local gloss = mk("Frame", {
        Parent = glossClip,
        Position = UDim2.new(0, -84, 0, -20),
        Size = UDim2.new(0, 84, 0, 190),
        BackgroundColor3 = Color3.fromRGB(255, 255, 255),
        BorderSizePixel = 0,
        Rotation = -24,
        Active = false,
    })
    mk("UIGradient", {
        Parent = gloss,
        Transparency = NumberSequence.new({
            NumberSequenceKeypoint.new(0, 1),
            NumberSequenceKeypoint.new(0.5, 0.88),
            NumberSequenceKeypoint.new(1, 1),
        }),
    })
    local titleIcon = makeIcon(card, GAME_ICONS[entry.Name] or "gamepad", 14, gameColor, {
        Position = UDim2.new(0, 12, 0, 138),
    })
    local titleLbl = mk("TextLabel", {
        Parent = card,
        Position = UDim2.new(0, 32, 0, 136),
        Size = UDim2.new(1, -44, 0, 18),
        BackgroundTransparency = 1,
        Text = GAME_TITLES[entry.Name] or entry.Name,
        Font = Enum.Font.GothamMedium,
        TextSize = 14,
        TextColor3 = gameColor,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        TextTruncate = Enum.TextTruncate.AtEnd,
    })
    if entry.Id == game.PlaceId then
        local badge = mk("TextLabel", {
            Parent = card,
            AnchorPoint = Vector2.new(1, 0),
            Position = UDim2.new(1, -8, 0, 8),
            Size = UDim2.new(0, 86, 0, 20),
            BackgroundColor3 = Theme.Accent,
            BorderSizePixel = 0,
            Text = "You're here",
            Font = Enum.Font.GothamBold,
            TextSize = 11,
            TextColor3 = Theme.OnAccent,
            TextXAlignment = Enum.TextXAlignment.Center,
        })
        mk("UICorner", { Parent = badge, CornerRadius = UDim.new(1, 0) })
    end
    card.MouseEnter:Connect(function()
        tween(card, { BackgroundColor3 = cardHoverTint }, 0.18)
        tween(thumbFade, { BackgroundColor3 = cardHoverTint }, 0.18)
        gloss.Position = UDim2.new(0, -84, 0, -20)
        tween(gloss, { Position = UDim2.new(0, 216, 0, -20) }, 0.55, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        tween(titleLbl, { TextColor3 = gameColorHover }, 0.18)
        tween(titleIcon, { ImageColor3 = gameColorHover }, 0.18)
        tween(cardStroke, { Color = gameColorHover, Transparency = 0.1 }, 0.18)
    end)
    card.MouseLeave:Connect(function()
        tween(card, { BackgroundColor3 = cardBlue }, 0.18)
        tween(thumbFade, { BackgroundColor3 = cardBlue }, 0.18)
        tween(titleLbl, { TextColor3 = gameColor }, 0.18)
        tween(titleIcon, { ImageColor3 = gameColor }, 0.18)
        tween(cardStroke, { Color = Theme.Border, Transparency = 0.35 }, 0.18)
    end)
    -- tap-vs-drag like the library: a press that travels opens nothing,
    -- so touch-scroll starting on a card stays a scroll
    local pressPos = nil
    card.InputBegan:Connect(function(input)
        if gameDialogOpen or os.clock() - lastDialogClose < 0.25 then return end
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            pressPos = input.Position
        end
    end)
    card.InputEnded:Connect(function(input)
        if not pressPos then return end
        local dx = input.Position.X - pressPos.X
        local dy = input.Position.Y - pressPos.Y
        pressPos = nil
        if dx * dx + dy * dy <= 100 then
            openGameDialog(entry)
        end
    end)
end

-- discord page: hub banner, server name, join (same copy pattern as before)
-- hub backdrop fills the page, edges melted into the card gradient so it
-- reads as atmosphere, not a pasted rectangle
local discordBg = mk("ImageLabel", {
    Parent = discordPage,
    Size = UDim2.new(1, 0, 1, 0),
    BackgroundTransparency = 1,
    Image = DISCORD_BANNER,
    ImageTransparency = 0.45,
    ScaleType = Enum.ScaleType.Crop,
})
local bgFadeBottom = mk("Frame", {
    Parent = discordPage,
    Position = UDim2.new(0, 0, 0.5, 0),
    Size = UDim2.new(1, 0, 0.5, 0),
    BackgroundColor3 = Color3.fromRGB(9, 17, 38),
    BorderSizePixel = 0,
})
mk("UIGradient", {
    Parent = bgFadeBottom,
    Rotation = 90,
    Transparency = NumberSequence.new({
        NumberSequenceKeypoint.new(0, 1),
        NumberSequenceKeypoint.new(0.5, 0.25),
        NumberSequenceKeypoint.new(1, 0),
    }),
})
local bgFadeTop = mk("Frame", {
    Parent = discordPage,
    Position = UDim2.new(0, 0, 0, 0),
    Size = UDim2.new(1, 0, 0, 40),
    BackgroundColor3 = Color3.fromRGB(24, 40, 72),
    BorderSizePixel = 0,
})
mk("UIGradient", {
    Parent = bgFadeTop,
    Rotation = 90,
    Transparency = NumberSequence.new({
        NumberSequenceKeypoint.new(0, 0),
        NumberSequenceKeypoint.new(1, 1),
    }),
})
-- no server-name label: the banner art already says FINWARE HUB, and
-- repeating it smaller over the artwork only fought the image
local discordSub = mk("TextLabel", {
    Parent = discordPage,
    Position = UDim2.new(0, 28, 0, 200),
    Size = UDim2.new(1, -56, 0, 20),
    BackgroundTransparency = 1,
    Text = "Keys, updates and fixes post here first.",
    Font = Enum.Font.GothamBold,
    TextSize = 15,
    TextColor3 = Theme.Text,
    TextStrokeTransparency = 0.6,
    TextStrokeColor3 = Color3.fromRGB(0, 0, 0),
    TextXAlignment = Enum.TextXAlignment.Left,
})
local joinBtn = mk("TextButton", {
    Parent = discordPage,
    Position = UDim2.new(0, 28, 0, 232),
    Size = UDim2.new(1, -56, 0, 38),
    BackgroundColor3 = Theme.Accent,
    BorderSizePixel = 0,
    Text = "",
    AutoButtonColor = false,
})
mk("UICorner", { Parent = joinBtn, CornerRadius = UDim.new(0, 9) })
local joinRow = mk("Frame", { Parent = joinBtn, Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1 })
mk("UIListLayout", {
    Parent = joinRow,
    FillDirection = Enum.FillDirection.Horizontal,
    VerticalAlignment = Enum.VerticalAlignment.Center,
    HorizontalAlignment = Enum.HorizontalAlignment.Center,
    Padding = UDim.new(0, 7),
})
makeIcon(joinRow, "discord", 15, Theme.OnAccent, { LayoutOrder = 1 })
local joinLbl = mk("TextLabel", {
    Parent = joinRow,
    Size = UDim2.new(0, 0, 1, 0),
    AutomaticSize = Enum.AutomaticSize.X,
    BackgroundTransparency = 1,
    Text = "Join the Discord",
    Font = Enum.Font.GothamBold,
    TextSize = 13,
    TextColor3 = Theme.OnAccent,
    TextXAlignment = Enum.TextXAlignment.Left,
    LayoutOrder = 2,
})
joinBtn.MouseEnter:Connect(function()
    tween(joinBtn, { BackgroundColor3 = Theme.Accent:Lerp(Color3.new(1, 1, 1), 0.15) }, 0.18)
end)
joinBtn.MouseLeave:Connect(function()
    tween(joinBtn, { BackgroundColor3 = Theme.Accent }, 0.18)
end)
joinBtn.MouseButton1Click:Connect(function()
    if copyToClipboard(DISCORD) then
        joinLbl.Text = "Copied!"
    else
        joinLbl.Text = "@wtf_renn"
    end
    task.delay(1.5, function()
        if joinLbl and joinLbl.Parent then joinLbl.Text = "Join the Discord" end
    end)
end)
local inviteLine = mk("TextLabel", {
    Parent = discordPage,
    AnchorPoint = Vector2.new(0.5, 0),
    Position = UDim2.new(0.5, 0, 0, 282),
    Size = UDim2.new(0, 300, 0, 14),
    BackgroundTransparency = 1,
    Text = "discord.gg/D9aNaPSpNw",
    Font = Enum.Font.Code,
    TextSize = 11,
    TextColor3 = Theme.Accent,
    TextXAlignment = Enum.TextXAlignment.Center,
})

-- about page
local aboutTitle = mk("TextLabel", {
    Parent = aboutPage,
    Position = UDim2.new(0, 28, 0, 20),
    Size = UDim2.new(0, 300, 0, 22),
    BackgroundTransparency = 1,
    Text = "About",
    Font = Enum.Font.GothamBold,
    TextSize = 20,
    TextColor3 = Theme.Text,
    TextXAlignment = Enum.TextXAlignment.Left,
})
local aboutDivider = mk("Frame", {
    Parent = aboutPage,
    Position = UDim2.new(0, 28, 0, 48),
    Size = UDim2.new(0, 386, 0, 1),
    BackgroundColor3 = Theme.Border,
    BackgroundTransparency = 0.5,
    BorderSizePixel = 0,
})
local creatorCard = mk("Frame", {
    Parent = aboutPage,
    Position = UDim2.new(0, 28, 0, 60),
    Size = UDim2.new(0, 386, 0, 72),
    BackgroundColor3 = Theme.Section,
    BackgroundTransparency = 0.35,
    BorderSizePixel = 0,
})
mk("UICorner", { Parent = creatorCard, CornerRadius = UDim.new(0, 12) })
mk("UIStroke", { Parent = creatorCard, Thickness = 1, Color = Theme.Border, Transparency = 0.5 })
local creatorMark = mk("ImageLabel", {
    Parent = creatorCard,
    Position = UDim2.new(0, 14, 0, 12),
    Size = UDim2.new(0, 48, 0, 48),
    BackgroundTransparency = 1,
    Image = LOGO_ID,
    ScaleType = Enum.ScaleType.Fit,
})
mk("UICorner", { Parent = creatorMark, CornerRadius = UDim.new(0, 12) })
mk("TextLabel", {
    Parent = creatorCard,
    Position = UDim2.new(0, 78, 0, 13),
    Size = UDim2.new(0, 200, 0, 20),
    BackgroundTransparency = 1,
    Text = "Ren",
    Font = Enum.Font.GothamBold,
    TextSize = 17,
    TextColor3 = Theme.Text,
    TextXAlignment = Enum.TextXAlignment.Left,
})
mk("TextLabel", {
    Parent = creatorCard,
    Position = UDim2.new(0, 78, 0, 36),
    Size = UDim2.new(0, 200, 0, 14),
    BackgroundTransparency = 1,
    Text = "Solo developer",
    Font = Enum.Font.Code,
    TextSize = 11,
    TextColor3 = Theme.SubText,
    TextXAlignment = Enum.TextXAlignment.Left,
})
mk("TextLabel", {
    Parent = creatorCard,
    Position = UDim2.new(0, 78, 0, 52),
    Size = UDim2.new(0, 200, 0, 14),
    BackgroundTransparency = 1,
    Text = "@wtf_renn",
    Font = Enum.Font.Code,
    TextSize = 11,
    TextColor3 = Theme.Accent,
    TextXAlignment = Enum.TextXAlignment.Left,
})
local creatorBadge = mk("TextLabel", {
    Parent = creatorCard,
    AnchorPoint = Vector2.new(1, 0.5),
    Position = UDim2.new(1, -14, 0.5, 0),
    Size = UDim2.new(0, 82, 0, 22),
    BackgroundColor3 = Theme.Accent,
    BackgroundTransparency = 0.88,
    BorderSizePixel = 0,
    Text = "CREATOR",
    Font = Enum.Font.GothamBold,
    TextSize = 10,
    TextColor3 = Theme.Text,
    TextXAlignment = Enum.TextXAlignment.Center,
    TextYAlignment = Enum.TextYAlignment.Center,
})
mk("UICorner", { Parent = creatorBadge, CornerRadius = UDim.new(1, 0) })
-- three plain info blocks, air between them. no headings, no card
local aboutBlocks = {
    "FinWare is a multi-game helper hub, built and maintained by one person.",
    "One key unlocks every supported game on this device. Keys are tied to your hardware id, so please don't share them.",
    "Free to run, key-gated through Aegis. After your first check your key saves on this machine and pre-fills next time. Support and updates live in the Discord tab.",
}
for i, block in ipairs(aboutBlocks) do
    local blockY = 148 + (i - 1) * 52
    mk("TextLabel", {
        Parent = aboutPage,
        Position = UDim2.new(0, 28, 0, blockY),
        Size = UDim2.new(0, 386, 0, 36),
        BackgroundTransparency = 1,
        Text = block,
        Font = Enum.Font.GothamMedium,
        TextSize = 12,
        TextColor3 = Theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        TextWrapped = true,
    })
end
-- aegis page: shield lockup, three info blocks, copyable links.
-- brand colors from aegisloader.com (graphite, lime accent #C6F36B)
-- hero, mirrored from aegisloader.com: headline left, shield right,
-- nothing else. buttons copy their links (no browser in client)
mk("ImageLabel", {
    Parent = aegisPage,
    Position = UDim2.new(0, 28, 0, 14),
    Size = UDim2.new(0, 18, 0, 20),
    BackgroundTransparency = 1,
    Image = AEGIS_LOGO_ID,
    ScaleType = Enum.ScaleType.Fit,
})
mk("TextLabel", {
    Parent = aegisPage,
    Position = UDim2.new(0, 54, 0, 14),
    Size = UDim2.new(0, 160, 0, 20),
    BackgroundTransparency = 1,
    Text = "AegisLoader",
    Font = Enum.Font.GothamBold,
    TextSize = 15,
    TextColor3 = Theme.Text,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextYAlignment = Enum.TextYAlignment.Center,
})
mk("Frame", {
    Parent = aegisPage,
    Position = UDim2.new(0, 28, 0, 44),
    Size = UDim2.new(0, 386, 0, 1),
    BackgroundColor3 = Theme.Border,
    BackgroundTransparency = 0.5,
    BorderSizePixel = 0,
})
local aegisShield = mk("ImageLabel", {
    Parent = aegisPage,
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.new(0, 334, 0, 164),
    Size = UDim2.new(0, 168, 0, 189),
    BackgroundTransparency = 1,
    Image = AEGIS_LOGO_ID,
    ImageColor3 = Color3.new(1, 1, 1),
    ScaleType = Enum.ScaleType.Fit,
})

task.spawn(function()
    while aegisShield.Parent do
        -- task.wait(3) paces the loop to the tween length. creating
        -- tweens back to back with no wait here spun thousands of Tween
        -- objects a second and ballooned memory (the 9GB crash). plain
        -- waits (not Completed:Wait) so a destroy mid-tween parks nothing
        tween(aegisShield, { Position = UDim2.new(0, 334, 0, 172) }, 3, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
        task.wait(3)
        if not aegisShield.Parent then break end
        tween(aegisShield, { Position = UDim2.new(0, 334, 0, 164) }, 3, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
        task.wait(3)
    end
end)
mk("TextLabel", {
    Parent = aegisPage,
    Position = UDim2.new(0, 28, 0, 110),
    Size = UDim2.new(0, 260, 0, 84),
    BackgroundTransparency = 1,
    Text = "Obfuscate<br/>your script.",
    Font = Enum.Font.GothamBold,
    TextSize = 36,
    TextColor3 = Theme.Text,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextYAlignment = Enum.TextYAlignment.Top,
    RichText = true,
})
mk("TextLabel", {
    Parent = aegisPage,
    Position = UDim2.new(0, 28, 0, 200),
    Size = UDim2.new(0, 260, 0, 18),
    BackgroundTransparency = 1,
    Text = "<font color=\"#ECEDEE\"><b>One line to share.</b></font> <font color=\"#9A9DA3\">Free to start.</font>",
    Font = Enum.Font.GothamMedium,
    TextSize = 13,
    TextColor3 = Theme.SubText,
    TextXAlignment = Enum.TextXAlignment.Left,
    RichText = true,
})
-- two bare text buttons (icon + label only, no pill, no stroke),
-- evenly split across the bottom row
local heroBtns = {
    { Label = "Discord", Url = "https://discord.gg/rWNkpWXfuH", W = 110, Icon = "aegis" },
    { Label = "aegisloader.com", Url = "https://aegisloader.com", W = 170, Icon = "aegis" },
}
for i, b in ipairs(heroBtns) do
    local btnX = 28 + (386 / #heroBtns) * (i - 0.5) - b.W / 2
    local btn = mk("TextButton", {
        Parent = aegisPage,
        Position = UDim2.new(0, btnX, 0, 288),
        Size = UDim2.new(0, b.W, 0, 34),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
    })
    local btnRow = mk("Frame", { Parent = btn, Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1 })
    mk("UIListLayout", {
        Parent = btnRow,
        FillDirection = Enum.FillDirection.Horizontal,
        VerticalAlignment = Enum.VerticalAlignment.Center,
        HorizontalAlignment = Enum.HorizontalAlignment.Center,
        Padding = UDim.new(0, 6),
    })
    makeIcon(btnRow, b.Icon, 16, b.Icon == "aegis" and Color3.new(1, 1, 1) or Theme.Text, { LayoutOrder = 1 })
    local btnLbl = mk("TextLabel", {
        Parent = btnRow,
        Size = UDim2.new(0, 0, 1, 0),
        AutomaticSize = Enum.AutomaticSize.X,
        BackgroundTransparency = 1,
        Text = b.Label,
        Font = b.Lime and Enum.Font.GothamBold or Enum.Font.GothamMedium,
        TextSize = 12,
        TextColor3 = b.Lime and Color3.fromRGB(14, 15, 16) or Theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Center,
        LayoutOrder = 2,
    })
    local url, orig = b.Url, b.Label
    btn.MouseButton1Click:Connect(function()
        if copyToClipboard(url) then
            btnLbl.Text = "Copied!"
        else
            btnLbl.Text = url
        end
        task.delay(1.5, function()
            if btnLbl.Parent then btnLbl.Text = orig end
        end)
    end)
end

-- tab buttons + switching. one accent wash pill shared by all tabs
-- slides to the selected button; hover only paints unselected tabs,
-- leave restores its own style; pages fade + slide between switches
local gateTabs = {}
local currentTabName = ""
local pageAnimToken = 0
local tabPill, manual
setTab = function(name)
    if gameDialogOpen or os.clock() - lastDialogClose < 0.25 then return end
    if name == currentTabName then return end
    currentTabName = name
    -- hidden focus: typing must not land in the off-screen Gate box.
    -- the box only activates on click; leaving Gate deactivates it
    -- outright (focus flag + held key cleared, native focus released)
    if name ~= "Gate" then
        if manual then
            manual.focus = false
            manual.heldKc = nil
        end
        if box and box:IsFocused() then
            pcall(function() box:ReleaseFocus(false) end)
        end
    end
    pageAnimToken += 1
    local token = pageAnimToken
    for tabName, tab in pairs(gateTabs) do
        local selected = tabName == name
        tab.Btn.BackgroundTransparency = 1
        tween(tab.Lbl, { TextColor3 = selected and Theme.Text or Theme.SubText }, 0.2)
        if not tab.PlainIcon then
            tween(tab.Icon, { ImageColor3 = selected and Theme.Accent or Theme.SubText }, 0.2)
        end
        if selected then
            tween(tabPill, { Position = UDim2.new(0, 12, 0, tab.Y + 4) }, 0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        end
        if selected then
            tab.Page.Visible = true
            tab.Page.GroupTransparency = 1
            tab.Page.Position = tab.PageBase + UDim2.new(0, 0, 0, 10)
            tween(tab.Page, { GroupTransparency = 0 }, 0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
            tween(tab.Page, { Position = tab.PageBase }, 0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        elseif tab.Page.Visible then
            tween(tab.Page, { GroupTransparency = 1 }, 0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
            local page = tab.Page
            task.delay(0.17, function()
                if token == pageAnimToken and page.Parent then
                    page.Visible = false
                end
            end)
        end
    end
end
local tabDefs = {
    { Name = "Gate", Icon = "home", Page = welcomePage },
    { Name = "Games", Icon = "gamepad", Label = "Games", Page = gamesPage },
    { Name = "Discord", Icon = "discord", Page = discordPage },
    { Name = "About", Icon = "info", Page = aboutPage },
    { Name = "Aegis", Icon = "aegis", Page = aegisPage, YOff = 7, PlainIcon = true },
}
-- one wash pill shared by every tab: it slides between buttons instead
-- of each tab carrying its own indicator bar
tabPill = mk("Frame", {
    Parent = body,
    Position = UDim2.new(0, 12, 0, 150),
    Size = UDim2.new(0, 94, 0, 28),
    BackgroundColor3 = Theme.Accent,
    BackgroundTransparency = 0.86,
    BorderSizePixel = 0,
    Active = false,
})
mk("UICorner", { Parent = tabPill, CornerRadius = UDim.new(0, 8) })
for i, def in ipairs(tabDefs) do
    local state = def.Name
    local tabY = 146 + (i - 1) * 39 + (def.YOff or 0)
    if def.YOff then
        mk("Frame", {
            Parent = body,
            Position = UDim2.new(0, 14, 0, tabY - 8),
            Size = UDim2.new(0, 90, 0, 1),
            BackgroundColor3 = Theme.Border,
            BackgroundTransparency = 0.4,
            BorderSizePixel = 0,
        })
    end
    local btn = mk("TextButton", {
        Parent = body,
        Position = UDim2.new(0, 8, 0, tabY),
        Size = UDim2.new(0, 102, 0, 36),
        BackgroundColor3 = Theme.Container,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
    })
    mk("UICorner", { Parent = btn, CornerRadius = UDim.new(0, 8) })
    -- hover wash: same inset size as the active pill, fainter. painting
    -- the whole button read bigger than the active state, which is wrong
    local hoverWash = mk("Frame", {
        Parent = btn,
        Position = UDim2.new(0, 4, 0, 4),
        Size = UDim2.new(0, 94, 0, 28),
        BackgroundColor3 = Theme.Hover,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Active = false,
    })
    mk("UICorner", { Parent = hoverWash, CornerRadius = UDim.new(0, 8) })
    local row = mk("Frame", { Parent = btn, Position = UDim2.new(0, 16, 0, 0), Size = UDim2.new(1, -16, 1, 0), BackgroundTransparency = 1 })
    mk("UIListLayout", {
        Parent = row,
        FillDirection = Enum.FillDirection.Horizontal,
        VerticalAlignment = Enum.VerticalAlignment.Center,
        Padding = UDim.new(0, 8),
    })
    local icon = makeIcon(row, def.Icon, 16, def.PlainIcon and Color3.new(1, 1, 1) or Theme.SubText, { LayoutOrder = 1 })
    local lbl = mk("TextLabel", {
        Parent = row,
        Size = UDim2.new(0, 0, 1, 0),
        AutomaticSize = Enum.AutomaticSize.X,
        BackgroundTransparency = 1,
        Text = def.Label or def.Name,
        Font = Enum.Font.GothamMedium,
        TextSize = 13,
        TextColor3 = Theme.SubText,
        TextXAlignment = Enum.TextXAlignment.Left,
        LayoutOrder = 2,
    })
    gateTabs[def.Name] = { Btn = btn, Page = def.Page, Lbl = lbl, Icon = icon, Y = tabY, PlainIcon = def.PlainIcon and true or false, PageBase = def.Page.Position }
    local tabName = def.Name
    btn.MouseButton1Click:Connect(function() setTab(tabName) end)
    btn.MouseEnter:Connect(function()
        if currentTabName ~= tabName then
            tween(hoverWash, { BackgroundTransparency = 0.82 }, 0.15)
        end
    end)
    btn.MouseLeave:Connect(function()
        if currentTabName ~= tabName then
            tween(hoverWash, { BackgroundTransparency = 1 }, 0.15)
        end
    end)
end
setTab("Gate")

local sideFoot = mk("TextLabel", {
    Parent = body,
    AnchorPoint = Vector2.new(0.5, 0),
    Position = UDim2.new(0, 59, 1, -12),
    Size = UDim2.new(0, 110, 0, 10),
    BackgroundTransparency = 1,
    Text = "One key, one device.",
    Font = Enum.Font.GothamMedium,
    TextSize = 9,
    TextColor3 = Theme.SubText,
    TextXAlignment = Enum.TextXAlignment.Center,
})
-- exit sits over the content top-right, above whichever page is showing
-- boxless exit glyph: no container, just the logout icon. red on
-- hover, brighter red on press, muted subtext at rest
local exitBtn = mk("TextButton", {
    Parent = body,
    Position = UDim2.new(1, -34, 0, 2),
    Size = UDim2.new(0, 26, 0, 26),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    Text = "",
    AutoButtonColor = false,
    ZIndex = 5,
})
local exitIcon = makeIcon(exitBtn, "logout", 16, Theme.SubText, {
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.new(0.5, 0, 0.5, 0),
})
local exitHovered = false
exitBtn.MouseEnter:Connect(function()
    exitHovered = true
    tween(exitIcon, { ImageColor3 = Theme.Error }, 0.15)
end)
exitBtn.MouseLeave:Connect(function()
    exitHovered = false
    tween(exitIcon, { ImageColor3 = Theme.SubText }, 0.15)
end)
exitBtn.MouseButton1Down:Connect(function()
    tween(exitIcon, { ImageColor3 = Theme.Error:Lerp(Color3.new(1, 1, 1), 0.2) }, 0.08)
end)
exitBtn.MouseButton1Up:Connect(function()
    tween(exitIcon, { ImageColor3 = exitHovered and Theme.Error or Theme.SubText }, 0.12)
end)

local setGateState
local statusToken = 0

local status = mk("TextLabel", {
    Parent = logPanel,
    Position = UDim2.new(0, 12, 0, 28),
    Size = UDim2.new(0, 362, 0, 16),
    BackgroundTransparency = 1,
    Text = "> ready, awaiting key input",
    Font = Enum.Font.Code,
    TextSize = 12,
    TextColor3 = Theme.SubText,
    TextXAlignment = Enum.TextXAlignment.Left,
    TextTruncate = Enum.TextTruncate.AtEnd,
})

local function sayGate(text, tone)
    local state = tone == "Bad" and "bad" or (tone == "Accent" and "good" or "neutral")
    setGateState(state, tostring(text or ""))
end

local function sayStatus(text, tone)
    local rendered = tostring(text or "")
    status.Visible = rendered ~= ""
    status.TextColor3 = tone == "Bad" and Theme.Error
        or (tone == "Accent" and Theme.Success or Theme.SubText)
    status.TextTransparency = 0
    statusToken += 1
    local token = statusToken
    status.Text = "> "
    task.spawn(function()
        for i = 1, #rendered do
            if token ~= statusToken or not status.Parent then return end
            status.Text = "> " .. rendered:sub(1, i)
            task.wait(0.018)
        end
    end)
end

-- key entry: one unified shell, submit pill inset on the right like a
-- modern search field. no layout row, absolute children all the way
local boxShell = mk("Frame", {
    Parent = welcomePage,
    AnchorPoint = Vector2.new(0, 0),
    Position = UDim2.new(0, 28, 0, 216),
    Size = UDim2.new(0, 386, 0, 48),
    BackgroundColor3 = Theme.Container,
    BorderSizePixel = 0,
})
mk("UICorner", { Parent = boxShell, CornerRadius = UDim.new(0, 8) })
local boxStroke = mk("UIStroke", { Parent = boxShell, Thickness = 1, Color = Theme.Border, Transparency = 0.5 })
mk("TextLabel", {
    Parent = boxShell,
    Position = UDim2.new(0, 14, 0.5, -8),
    Size = UDim2.new(0, 24, 0, 16),
    BackgroundTransparency = 1,
    Text = ">_",
    Font = Enum.Font.Code,
    TextSize = 13,
    TextColor3 = Theme.Accent,
    TextXAlignment = Enum.TextXAlignment.Left,
})
box = mk("TextBox", {
    Parent = boxShell,
    Position = UDim2.new(0, 40, 0, 0),
    Size = UDim2.new(1, -144, 1, 0),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    Text = "",
    PlaceholderText = "paste your key",
    PlaceholderColor3 = Theme.SubText:Lerp(Theme.Background, 0.4),
    Font = Enum.Font.Code,
    TextSize = 13,
    TextColor3 = Theme.Text,
    TextXAlignment = Enum.TextXAlignment.Left,
    Active = true,
    ZIndex = 2,
    ClearTextOnFocus = false,
    -- platform split is resolved when manual.isMobile is known below:
    -- desktop flips this off for the manual engine; mobile leaves the
    -- textbox plain native (OS keyboard + long-press paste are native)
    TextEditable = true,
})
-- NOTE: no CaptureFocus-on-tap here or on the box. debug logs proved
-- native tap focus works (boxClick + FOCUSED on every click), and
-- CaptureFocus after the native caret placement reset the caret to
-- position 0, so Backspace/delete appeared dead. let the TextBox
-- handle its own taps untouched
box.Focused:Connect(function()
    tween(boxStroke, { Color = Theme.Accent, Transparency = 0.15 }, 0.2)
end)
-- 23-char cap + no spaces, on the display box itself: covers clients
-- whose native editing bypasses the proxy/manual paths entirely
box:GetPropertyChangedSignal("Text"):Connect(function()
    local t = box.Text:gsub("%s", "")
    if #t > 23 then t = string.sub(t, 1, 23) end
    if t ~= box.Text then box.Text = t end
end)
box.FocusLost:Connect(function()
    tween(boxStroke, { Color = Theme.Border, Transparency = 0.5 }, 0.2)
end)
-- console-style history: up/down recall previously submitted keys
local keyHistory = {}
local historyIdx = 0
local boxFocused = false
box.Focused:Connect(function() boxFocused = true end)
box.FocusLost:Connect(function()
    boxFocused = false
    local v = tostring(box.Text or ""):gsub("%s", "")
    if v ~= "" and (not keyHistory[1] or keyHistory[1] ~= v) then
        table.insert(keyHistory, 1, v)
        if #keyHistory > 5 then table.remove(keyHistory) end
    end
    historyIdx = 0
end)
-- no sunk check: a focused TextBox consumes arrow keys itself, so
-- gameProcessedEvent is true for exactly the presses recall needs.
-- boxFocused already gates this to when the box owns the keyboard
local historyStash = ""
-- manual edit engine. some executors (Madium and friends) deliver keys
-- to UIS and fire Focused, yet the native TextBox never edits (proven
-- by debug logs: KEY events, zero TEXT changes). the display box is
-- TextEditable=false everywhere; desktop edits through this engine,
-- mobile edits through a hidden proxy textbox that summons the OS
-- keyboard and mirrors into the same state. healthy desktop clients
-- are detected on the first character key and keep native behavior
-- only if they ignored TextEditable (text changes on its own)
local manual = { caret = 1, blink = true, uis = game:GetService("UserInputService"), ts = game:GetService("TextService") }
manual.isMobile = manual.uis.TouchEnabled and not manual.uis.KeyboardEnabled
box.TextEditable = not manual.isMobile
manual.chars = {
    Zero = "0", One = "1", Two = "2", Three = "3", Four = "4",
    Five = "5", Six = "6", Seven = "7", Eight = "8", Nine = "9",
    Minus = "-", Equals = "=", LeftBracket = "[", RightBracket = "]",
    BackSlash = "\\", Semicolon = ";", Quote = "'", Comma = ",",
    Period = ".", Slash = "/",
}
manual.clampCaret = function(t)
    if manual.caret < 1 then manual.caret = 1 end
    if manual.caret > #t + 1 then manual.caret = #t + 1 end
end
manual.sync = function()
    manual.clampCaret(box.Text)
    box.CursorPosition = manual.caret
end
manual.prefixW = function(txt)
    local ok, w = pcall(function()
        return manual.ts:GetTextSize(txt, 13, Enum.Font.Code, Vector2.new(100000, 100)).X
    end)
    if ok and type(w) == "number" then return w end
    return #txt * 7.8
end
manual.range = function()
    if not manual.anchor then return nil end
    return math.min(manual.anchor, manual.caret), math.max(manual.anchor, manual.caret)
end
manual.render = function()
    local t = box.Text
    local lo, hi = manual.range()
    if lo and hi and hi > lo then
        local x1 = math.min(282, 40 + manual.prefixW(string.sub(t, 1, lo - 1)))
        local x2 = math.min(282, 40 + manual.prefixW(string.sub(t, 1, hi - 1)))
        manual.selFrame.Position = UDim2.new(0, x1, 0, 8)
        manual.selFrame.Size = UDim2.new(0, math.max(2, x2 - x1), 0, 32)
        manual.selFrame.Visible = true
    else
        manual.selFrame.Visible = false
    end
    manual.clampCaret(t)
    manual.caretFrame.Position = UDim2.new(0, 40 + manual.prefixW(string.sub(t, 1, manual.caret - 1)) - 1, 0, 14)
    manual.caretFrame.Visible = (manual.focus or boxFocused) and manual.blink
end
manual.selFrame = mk("Frame", {
    Parent = boxShell,
    Position = UDim2.new(0, 40, 0, 8),
    Size = UDim2.new(0, 2, 0, 32),
    BackgroundColor3 = Theme.Accent,
    BackgroundTransparency = 0.75,
    BorderSizePixel = 0,
    ZIndex = 1,
    Visible = false,
})
manual.requestFocus = function()
    manual.focus = true
    box:CaptureFocus()
end
manual.caretFrame = mk("Frame", {
    Parent = boxShell,
    Position = UDim2.new(0, 40, 0, 14),
    Size = UDim2.new(0, 2, 0, 20),
    BackgroundColor3 = Theme.Text,
    BorderSizePixel = 0,
    ZIndex = 3,
    Visible = false,
})
task.spawn(function()
    while boxShell.Parent do
        manual.blink = not manual.blink
        manual.render()
        task.wait(0.55)
    end
end)
manual.deleteRange = function()
    local lo, hi = manual.range()
    if not lo then return false end
    local t = box.Text
    box.Text = string.sub(t, 1, lo - 1) .. string.sub(t, hi)
    manual.caret = lo
    manual.anchor = nil
    return true
end
manual.edit = function(ch, isBack, isDel)
    if manual.anchor then
        manual.deleteRange()
        if isBack or isDel then
            manual.sync()
            manual.render()
            return
        end
    end
    local t = box.Text
    manual.clampCaret(t)
    local s = manual.caret
    if isBack then
        if s > 1 then
            box.Text = string.sub(t, 1, s - 2) .. string.sub(t, s)
            manual.caret = s - 1
        end
    elseif isDel then
        if s <= #t then
            box.Text = string.sub(t, 1, s - 1) .. string.sub(t, s + 1)
        end
    else
        if #t >= 23 then return end
        box.Text = string.sub(t, 1, s - 1) .. ch .. string.sub(t, s)
        manual.caret = s + 1
    end
    box.CursorPosition = manual.caret
    manual.render()
end
manual.paste = function()
    local getter = getclipboard or readclipboard
    if type(getter) ~= "function" and genv then
        getter = genv.getclipboard or genv.readclipboard
    end
    if type(getter) ~= "function" and getgenv then
        local okG, g = pcall(getgenv)
        if okG and type(g) == "table" then getter = g.getclipboard or g.readclipboard end
    end
    if type(getter) ~= "function" then return false end
    local ok, clip = pcall(getter)
    if not ok or type(clip) ~= "string" then return false end
    clip = clip:gsub("%s", "")
    if #clip > 23 then clip = string.sub(clip, 1, 23) end
    if manual.anchor then manual.edit(nil, true, false) end
    for i = 1, #clip do manual.edit(string.sub(clip, i, i), false, false) end
    return true
end
manual.pasteAll = function()
    local getter = getclipboard or readclipboard
    if type(getter) ~= "function" and genv then getter = genv.getclipboard or genv.readclipboard end
    if type(getter) ~= "function" and getgenv then
        local okG, g = pcall(getgenv)
        if okG and type(g) == "table" then getter = g.getclipboard or g.readclipboard end
    end
    local clip = nil
    if type(getter) == "function" then
        local ok, res = pcall(getter)
        if ok and type(res) == "string" then clip = res end
    end
    if not clip then
        sayStatus(manual.isMobile and "Paste unavailable, type it or use copy-paste in the keyboard" or "Paste unavailable here, type the key", nil)
        return
    end
    clip = clip:gsub("%s", "")
    if #clip > 23 then clip = string.sub(clip, 1, 23) end
    if clip == "" then
        sayStatus("Nothing to paste, clipboard is empty", nil)
        return
    end
    box.Text = clip
    manual.caret = #clip + 1
    manual.anchor = nil
    box.CursorPosition = manual.caret
    manual.render()
    sayStatus("Pasted.", "Accent")
    if manual.isMobile then manual.requestFocus() end
end
manual.pasteAttempt = function()
    if not manual.paste() then sayStatus("Paste unavailable here, type the key", nil) end
end
manual.copy = function(cut)
    local t = box.Text
    local lo, hi = manual.range()
    local clip = lo and string.sub(t, lo, hi - 1) or t
    if type(setclipboard) == "function" then pcall(setclipboard, clip) end
    if cut then
        if lo then manual.deleteRange() else box.Text = "" manual.caret = 1 end
        manual.sync()
        manual.render()
    end
end
manual.arm = function()
    manual.mode = true
    local cp = box.CursorPosition
    manual.caret = (cp and cp > 0) and cp or (#box.Text + 1)
    manual.clampCaret(box.Text)
    box.CursorPosition = manual.caret
    manual.render()
end
manual.placeCaret = function(input, keepAnchor)
    local relX = input.Position.X - box.AbsolutePosition.X
    local t = box.Text
    local best = 1
    for i = 1, #t + 1 do if manual.prefixW(string.sub(t, 1, i - 1)) <= relX then best = i end end
    manual.caret = best
    if not keepAnchor then manual.anchor = nil end
    box.CursorPosition = best
    manual.render()
end
box.Focused:Connect(function()
    manual.focus = true
    manual.render()
end)
box.FocusLost:Connect(function()
    manual.focus = false
    manual.heldKc = nil
    manual.render()
end)
box.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        manual.focus = true
        if not manual.isMobile then
            manual.placeCaret(input)
            manual.dragC = manual.caret
            manual.dragX = input.Position.X
        end
    end
end)
manual.dragConn = manual.uis.InputChanged:Connect(function(input)
    if manual.isMobile or not manual.dragC then return end
    if input.UserInputType ~= Enum.UserInputType.MouseMovement then return end
    if not manual.uis:IsMouseButtonPressed(Enum.UserInputType.MouseButton1) then manual.dragC = nil return end
    if not manual.anchor and math.abs(input.Position.X - manual.dragX) > 4 then manual.anchor = manual.dragC end
    if manual.anchor then manual.placeCaret(input, true) end
end)
boxShell.InputBegan:Connect(function(input)
    if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then return end
    manual.focus = true
    local p, bp, bs = input.Position, box.AbsolutePosition, box.AbsoluteSize
    if p.X >= bp.X and p.X <= bp.X + bs.X and p.Y >= bp.Y and p.Y <= bp.Y + bs.Y then
        if not manual.isMobile then manual.placeCaret(input) end
    else
        manual.requestFocus()
    end
end)
manual.lastKey, manual.lastTime = "", 0
local historyConn = manual.uis.InputBegan:Connect(function(input)
    if not (boxFocused or manual.focus) then return end
    if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
        manual.pendingBack = nil
        manual.heldKc = nil
    end
    local kc = input.KeyCode.Name
    local now = os.clock()
    if kc == manual.lastKey and now - manual.lastTime < 0.012 then return end
    manual.lastKey, manual.lastTime = kc, now
    if kc == "LeftControl" or kc == "RightControl" then manual.ctrl = true end
    if input.KeyCode == Enum.KeyCode.Up then
        if #keyHistory > 0 then
            if historyIdx == 0 then historyStash = box.Text end
            historyIdx = math.min(historyIdx + 1, #keyHistory)
            box.Text = keyHistory[historyIdx]
            manual.caret = #box.Text + 1
            manual.anchor = nil
            box.CursorPosition = manual.caret
            manual.render()
        end
    elseif input.KeyCode == Enum.KeyCode.Down then
        if historyIdx > 0 then
            historyIdx -= 1
            box.Text = historyIdx > 0 and keyHistory[historyIdx] or historyStash
            manual.caret = #box.Text + 1
            manual.anchor = nil
            box.CursorPosition = manual.caret
            manual.render()
        end
    else
        local isBack = kc == "Backspace"
        local isDel = kc == "Delete"
        local ch = #kc == 1 and kc or manual.chars[kc]
        if ch and #kc == 1 and kc:match("^%a$") then
            local shiftHeld = manual.uis:IsKeyDown(Enum.KeyCode.LeftShift) or manual.uis:IsKeyDown(Enum.KeyCode.RightShift)
            ch = shiftHeld and string.upper(ch) or string.lower(ch)
        end
        local shiftHeld = manual.uis:IsKeyDown(Enum.KeyCode.LeftShift) or manual.uis:IsKeyDown(Enum.KeyCode.RightShift)
        if not manual.mode and not manual.isMobile and manual.ctrl and (kc == "A" or kc == "C" or kc == "X" or kc == "V") then manual.arm() end
        if manual.mode then
            if kc == "Return" then
                submitGate()
            elseif kc == "Escape" then
                pcall(function() box:ReleaseFocus(false) end)
            elseif manual.ctrl and kc == "V" then
                manual.pasteAttempt()
            elseif manual.ctrl and kc == "C" then
                manual.copy(false)
            elseif manual.ctrl and kc == "X" then
                manual.copy(true)
            elseif manual.ctrl and kc == "A" then
                manual.anchor = 1
                manual.caret = #box.Text + 1
                manual.sync()
                manual.render()
            elseif kc == "Left" then
                if shiftHeld then
                    if not manual.anchor then manual.anchor = manual.caret end
                    manual.caret -= 1
                elseif manual.anchor then
                    manual.caret = math.min(manual.anchor, manual.caret)
                    manual.anchor = nil
                else
                    manual.caret -= 1
                end
                manual.sync()
                manual.render()
            elseif kc == "Right" then
                if shiftHeld then
                    if not manual.anchor then manual.anchor = manual.caret end
                    manual.caret += 1
                elseif manual.anchor then
                    manual.caret = math.max(manual.anchor, manual.caret)
                    manual.anchor = nil
                else
                    manual.caret += 1
                end
                manual.sync()
                manual.render()
            elseif kc == "Home" then
                if shiftHeld and not manual.anchor then manual.anchor = manual.caret end
                manual.caret = 1
                if not shiftHeld then manual.anchor = nil end
                manual.sync()
                manual.render()
            elseif kc == "End" then
                if shiftHeld and not manual.anchor then manual.anchor = manual.caret end
                manual.caret = #box.Text + 1
                if not shiftHeld then manual.anchor = nil end
                manual.sync()
                manual.render()
            elseif ch or isBack or isDel then
                manual.edit(ch, isBack, isDel)
                manual.heldKc = kc
                manual.nextRepeat = os.clock() + 0.45
            end
        elseif not manual.isMobile then
            if ch then
                local before = box.Text
                local pendingCh = ch
                task.defer(function()
                    if manual.mode or not (boxFocused or manual.focus) then return end
                    if box.Text == before then
                        manual.arm()
                        manual.edit(pendingCh, false, false)
                    end
                end)
            elseif isBack then
                if manual.pendingBack ~= nil then
                    if box.Text == manual.pendingBack and #box.Text > 0 then
                        manual.arm()
                        manual.edit(nil, true, false)
                    end
                    manual.pendingBack = nil
                else
                    manual.pendingBack = box.Text
                end
            end
        end
    end
end)
manual.ctrlConn = manual.uis.InputEnded:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.MouseButton1 then manual.dragC = nil end
    local n = input.KeyCode.Name
    if n == "LeftControl" or n == "RightControl" then manual.ctrl = false end
    if n == manual.heldKc then manual.heldKc = nil end
end)
task.spawn(function()
    while gui.Parent do
        local kc = manual.heldKc
        if kc and manual.mode and (boxFocused or manual.focus) and os.clock() >= (manual.nextRepeat or 0) then
            local isBack = kc == "Backspace"
            local isDel = kc == "Delete"
            local ch = #kc == 1 and kc or manual.chars[kc]
            if ch and #kc == 1 and kc:match("^%a$") then
                local shiftHeld = manual.uis:IsKeyDown(Enum.KeyCode.LeftShift) or manual.uis:IsKeyDown(Enum.KeyCode.RightShift)
                ch = shiftHeld and string.upper(ch) or string.lower(ch)
            end
            if kc == "V" and manual.ctrl then
                manual.paste()
            elseif ch or isBack or isDel then
                manual.edit(ch, isBack, isDel)
            end
            manual.nextRepeat = os.clock() + 0.06
        end
        task.wait(0.03)
    end
end)
gui.Destroying:Connect(function()
    historyConn:Disconnect()
    if manual.ctrlConn then manual.ctrlConn:Disconnect() end
    if manual.dragConn then manual.dragConn:Disconnect() end
end)

-- submit pill inset inside the key shell, right edge
local checkBtn = mk("TextButton", {
    Parent = boxShell,
    Size = UDim2.new(0, 98, 0, 36),
    Position = UDim2.new(1, -104, 0, 6),
    BackgroundColor3 = Theme.Accent,
    BorderSizePixel = 0,
    Text = "",
    AutoButtonColor = false,
})
mk("UICorner", { Parent = checkBtn, CornerRadius = UDim.new(0, 6) })
local checkRow = mk("Frame", { Parent = checkBtn, Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1 })
mk("UIListLayout", {
    Parent = checkRow,
    FillDirection = Enum.FillDirection.Horizontal,
    VerticalAlignment = Enum.VerticalAlignment.Center,
    HorizontalAlignment = Enum.HorizontalAlignment.Center,
    Padding = UDim.new(0, 7),
})
local checkIcon = makeIcon(checkRow, "arrowRight", 15, Theme.OnAccent, { LayoutOrder = 1 })
local checkLbl = mk("TextLabel", {
    Parent = checkRow,
    Size = UDim2.new(0, 58, 1, 0),
    BackgroundTransparency = 1,
    Text = "Submit",
    Font = Enum.Font.GothamMedium,
    TextSize = 13,
    TextColor3 = Theme.OnAccent,
    TextXAlignment = Enum.TextXAlignment.Left,
    LayoutOrder = 2,
})
local getBtn = mk("TextButton", {
    Parent = welcomePage,
    Position = UDim2.new(0, 298, 0, 274),
    Size = UDim2.new(0, 110, 0, 28),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    Text = "",
    AutoButtonColor = false,
})
local getRow = mk("Frame", { Parent = getBtn, Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1 })
mk("UIListLayout", {
    Parent = getRow,
    FillDirection = Enum.FillDirection.Horizontal,
    VerticalAlignment = Enum.VerticalAlignment.Center,
    -- right-aligned so the block's right edge sits flush under Submit;
    -- the fixed icon slot absorbs the pulse without moving the text
    HorizontalAlignment = Enum.HorizontalAlignment.Right,
    Padding = UDim.new(0, 5),
})
-- fixed slot on the left: the pulse scales the icon inside it, so the
-- text after the slot never shifts when the icon expands
local getIconSlot = mk("Frame", {
    Parent = getRow,
    Size = UDim2.new(0, 22, 0, 28),
    BackgroundTransparency = 1,
    LayoutOrder = 1,
})
local getIcon = makeIcon(getIconSlot, "copy", 12, Theme.Text, {
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.new(0.5, 0, 0.5, 0),
})
-- one label per character so the hint sweep can light the text itself,
-- character by character, with no container glow around it
local getCharsFrame = mk("Frame", {
    Parent = getRow,
    Size = UDim2.new(0, 0, 1, 0),
    AutomaticSize = Enum.AutomaticSize.X,
    BackgroundTransparency = 1,
    LayoutOrder = 2,
})
mk("UIListLayout", {
    Parent = getCharsFrame,
    FillDirection = Enum.FillDirection.Horizontal,
    VerticalAlignment = Enum.VerticalAlignment.Center,
    Padding = UDim.new(0, 0),
})
local getTargets = {
    { obj = getIcon, center = 0, flashAt = -10, pass = 0 },
}
getTargets[1].set = function(c) getIcon.ImageColor3 = c end
for i = 1, #"[get key]" do
    local ch = string.sub("[get key]", i, i)
    local lbl = mk("TextLabel", {
        Parent = getCharsFrame,
        Size = ch == " " and UDim2.new(0, 7, 1, 0) or UDim2.new(0, 0, 1, 0),
        AutomaticSize = ch == " " and Enum.AutomaticSize.None or Enum.AutomaticSize.X,
        BackgroundTransparency = 1,
        Text = ch,
        Font = Enum.Font.Code,
        TextSize = 12,
        TextColor3 = Theme.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
    })
    local target = { obj = lbl, center = 0, flashAt = -10, pass = 0 }
    target.set = function(c) lbl.TextColor3 = c end
    table.insert(getTargets, target)
end
-- hover lifts the resting colour; the sweep loop reads getBaseColor
-- every frame, so hover and flash compose instead of fighting
local getBaseColor = Theme.Text
getBtn.MouseEnter:Connect(function() getBaseColor = Theme.Accent end)
getBtn.MouseLeave:Connect(function() getBaseColor = Theme.Text end)

-- the sweep: a bright blue front crosses the link every few seconds.
-- whatever it touches flashes blue, then eases back to rest over ~1s
task.spawn(function()
    while getBtn.Parent and getCharsFrame.AbsoluteSize.X == 0 do
        task.wait()
    end
    if not getBtn.Parent then return end
    -- the service-dot green (Main / Backup indicators): pure saturated
    -- green, reads bright without washing toward white
    local flashColor = Color3.fromRGB(40, 200, 64)
    local function applyColors()
        local now = os.clock()
        for _, tg in ipairs(getTargets) do
            local elapsed = now - tg.flashAt
            if elapsed < 1.1 then
                tg.set(flashColor:Lerp(getBaseColor, elapsed / 1.1))
            else
                tg.set(getBaseColor)
            end
        end
        -- the icon pulses when the front reaches it: bright cyan flash
        -- plus a quick scale bump that settles back to 12px
        local iconElapsed = now - getTargets[1].flashAt
        local iconSize = 12
        if iconElapsed < 0.55 then
            iconSize = 12 + 7 * math.sin((iconElapsed / 0.55) * math.pi)
        end
        getIcon.Size = UDim2.new(0, iconSize, 0, iconSize)
    end
    while getBtn.Parent do
        -- re-measure every pass: layout is settled by now, and one
        -- stale center would hide the sweep entirely
        local origin = getBtn.AbsolutePosition.X
        for _, tg in ipairs(getTargets) do
            tg.center = (tg.obj.AbsolutePosition.X + tg.obj.AbsoluteSize.X / 2) - origin
        end
        local passId = os.clock()
        -- sequence: the icon pulses first, then the front runs the text
        getTargets[1].pass = passId
        getTargets[1].flashAt = os.clock()
        local sweepStart = os.clock()
        while getBtn.Parent and os.clock() - sweepStart < 0.9 do
            local front = -12 + (144 / 0.9) * (os.clock() - sweepStart)
            for i, tg in ipairs(getTargets) do
                if i > 1 and tg.pass ~= passId and front >= tg.center then
                    tg.pass = passId
                    tg.flashAt = os.clock()
                end
            end
            applyColors()
            task.wait()
        end
        local idleEnd = os.clock() + 2 + math.random() * 2
        while getBtn.Parent and os.clock() < idleEnd do
            applyColors()
            task.wait()
        end
    end
end)

-- paste button: replaces the whole box with the latest clipboard
-- contents (cleaned to key format). plain text button like [get key]
manual.pasteBtn = mk("TextButton", {
    Parent = welcomePage,
    Position = UDim2.new(0, 192, 0, 270),
    Size = UDim2.new(0, 88, 0, 28),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    Text = "",
    AutoButtonColor = false,
})
local pasteRow = mk("Frame", { Parent = manual.pasteBtn, Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1 })
mk("UIListLayout", {
    Parent = pasteRow,
    FillDirection = Enum.FillDirection.Horizontal,
    VerticalAlignment = Enum.VerticalAlignment.Center,
    HorizontalAlignment = Enum.HorizontalAlignment.Center,
    Padding = UDim.new(0, 6),
})
manual.pasteIcon = makeIcon(pasteRow, "clipboard", 14, Theme.Text, { LayoutOrder = 1 })
manual.pasteLbl = mk("TextLabel", {
    Parent = pasteRow,
    Size = UDim2.new(0, 0, 1, 0),
    AutomaticSize = Enum.AutomaticSize.X,
    BackgroundTransparency = 1,
    Text = "Paste",
    Font = Enum.Font.GothamMedium,
    TextSize = 12,
    TextColor3 = Theme.Text,
    TextXAlignment = Enum.TextXAlignment.Left,
    LayoutOrder = 2,
})
manual.pasteBtn.MouseEnter:Connect(function()
    manual.pasteLbl.TextColor3 = Theme.Accent
    manual.pasteIcon.ImageColor3 = Theme.Accent
end)
manual.pasteBtn.MouseLeave:Connect(function()
    manual.pasteLbl.TextColor3 = Theme.Text
    manual.pasteIcon.ImageColor3 = Theme.Text
end)
manual.pasteBtn.MouseButton1Click:Connect(function()
    manual.pasteAll()
end)

-- auto-submit toggle: remembered across executes, off by default. when on,
-- the saved key submits the moment the gate builds, intro be damned
local autoSubmitOn = readAutoSubmit()
local toggleBtn = mk("TextButton", {
    Parent = welcomePage,
    Position = UDim2.new(0, 24, 0, 268),
    Size = UDim2.new(0, 160, 0, 32),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    Text = "",
    AutoButtonColor = false,
})
local toggleBox = mk("Frame", {
    Parent = toggleBtn,
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.new(0, 15, 0.5, 0),
    Size = UDim2.new(0, 22, 0, 22),
    BackgroundColor3 = Theme.Container,
    BorderSizePixel = 0,
})
mk("UICorner", { Parent = toggleBox, CornerRadius = UDim.new(0, 6) })
local toggleStroke = mk("UIStroke", { Parent = toggleBox, Thickness = 1, Color = Theme.Border, Transparency = 0.5 })
local toggleCheck = mk("TextLabel", {
    Parent = toggleBox,
    Size = UDim2.new(1, 0, 1, 0),
    BackgroundTransparency = 1,
    Text = "✓",
    Font = Enum.Font.GothamBold,
    TextSize = 14,
    TextColor3 = Theme.Accent,
    TextXAlignment = Enum.TextXAlignment.Center,
    TextYAlignment = Enum.TextYAlignment.Center,
})
mk("TextLabel", {
    Parent = toggleBtn,
    Position = UDim2.new(0, 34, 0, 7),
    Size = UDim2.new(0, 120, 0, 18),
    BackgroundTransparency = 1,
    Text = "Auto-submit",
    Font = Enum.Font.Code,
    TextSize = 13,
    TextColor3 = Theme.Text,
    TextXAlignment = Enum.TextXAlignment.Left,
})
local function refreshAutoToggle(animate)
    if animate == false then
        toggleCheck.TextTransparency = autoSubmitOn and 0 or 1
        toggleCheck.TextColor3 = autoSubmitOn and Theme.OnAccent or Theme.Accent
        toggleStroke.Color = autoSubmitOn and Theme.Accent or Theme.Border
        toggleStroke.Transparency = autoSubmitOn and 0.15 or 0.25
        toggleBox.BackgroundColor3 = autoSubmitOn and Theme.Accent or Theme.Container
        toggleBox.BackgroundTransparency = autoSubmitOn and 0.82 or 0
        return
    end
    -- pop: the box kicks out and settles, the fill washes accent, and
    -- the check draws in with an overshoot before resting at 14px
    toggleBox.Size = UDim2.new(0, 25, 0, 25)
    tween(toggleBox, { Size = UDim2.new(0, 22, 0, 22) }, 0.22, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
    tween(toggleBox, {
        BackgroundColor3 = autoSubmitOn and Theme.Accent or Theme.Container,
        BackgroundTransparency = autoSubmitOn and 0.82 or 0,
    }, 0.2)
    tween(toggleStroke, {
        Color = autoSubmitOn and Theme.Accent or Theme.Border,
        Transparency = autoSubmitOn and 0.15 or 0.25,
    }, 0.2)
    if autoSubmitOn then
        toggleCheck.TextSize = 4
        tween(toggleCheck, { TextTransparency = 0, TextSize = 17, TextColor3 = Theme.OnAccent }, 0.16, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
        task.delay(0.16, function()
            if toggleCheck.Parent then
                tween(toggleCheck, { TextSize = 14 }, 0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
            end
        end)
    else
        tween(toggleCheck, { TextTransparency = 1, TextSize = 8 }, 0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
    end
end
refreshAutoToggle(false)
toggleBtn.MouseButton1Click:Connect(function()
    autoSubmitOn = not autoSubmitOn
    writeAutoSubmit(autoSubmitOn)
    refreshAutoToggle()
    if autoSubmitOn and tostring(box.Text or ""):gsub("%s", "") == "" then
        sayStatus("paste a key first - it auto-submits on execute", nil)
    end
end)


setGateState = function(state, text)
    local good = state == "good"
    local bad = state == "bad"
    local rendered = tostring(text or "")
    local tag = bad and "[err] " or (rendered == "Authenticating..." and "[auth] " or (good and "[ok] " or "[info] "))
    status.Visible = rendered ~= ""
    status.TextColor3 = bad and Theme.Error or (good and Theme.Success or Theme.SubText)
    status.TextTransparency = 0
    statusToken += 1
    local token = statusToken
    status.Text = tag
    task.spawn(function()
        for i = 1, #rendered do
            if token ~= statusToken or not status.Parent then return end
            status.Text = tag .. rendered:sub(1, i)
            task.wait(0.018)
        end
    end)

    boxStroke.Color = bad and Theme.Error or (good and Theme.Success or Theme.Border)
    boxStroke.Transparency = (good or bad) and 0 or 0.5
    checkBtn.BackgroundColor3 = bad and Theme.Error or (good and Theme.Success or Theme.Accent)
    checkLbl.TextColor3 = Theme.OnAccent
    checkIcon.Image = bad and ICONS.error or (good and ICONS.success or ICONS.arrowRight)
end

local function burst()
    -- restrained cobalt rings plus a few steel sparks, no rainbow confetti
    local ringColors = { Theme.Success, Theme.Accent }
    for i = 1, 2 do
        local ring = mk("Frame", {
            Parent = overlay,
            Size = UDim2.new(0, 70, 0, 70),
            Position = UDim2.new(0.5, 0, 0.5, 10),
            AnchorPoint = Vector2.new(0.5, 0.5),
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            ZIndex = 0,
        })
        mk("UICorner", { Parent = ring, CornerRadius = UDim.new(1, 0) })
        local stroke = mk("UIStroke", {
            Parent = ring,
            Thickness = 2,
            Color = ringColors[i],
            Transparency = 0.45,
        })
        tween(ring, { Size = UDim2.new(0, 420 + i * 70, 0, 420 + i * 70) }, 0.65, Enum.EasingStyle.Quint)
        tween(stroke, { Transparency = 1 }, 0.65, Enum.EasingStyle.Quint)
        task.delay(0.7, function() if ring.Parent then ring:Destroy() end end)
    end

    local sparkColors = { Theme.Success, Theme.Accent, Theme.Text }
    for i = 1, 12 do
        local p = mk("Frame", {
            Parent = overlay,
            Size = UDim2.new(0, 4, 0, 4),
            Position = UDim2.new(0.5, 0, 0.5, 10),
            AnchorPoint = Vector2.new(0.5, 0.5),
            BackgroundColor3 = sparkColors[(i % 3) + 1],
            BackgroundTransparency = 0.2,
            BorderSizePixel = 0,
            ZIndex = 72,
        })
        mk("UICorner", { Parent = p, CornerRadius = UDim.new(1, 0) })
        local angle = (i / 12) * math.pi * 2 + math.random() * 0.25
        local dist = 70 + math.random(0, 70)
        tween(p, {
            Position = UDim2.new(0.5, math.cos(angle) * dist, 0.5, 10 + math.sin(angle) * dist),
            BackgroundTransparency = 1,
        }, 0.55, Enum.EasingStyle.Quart)
        task.delay(0.6, function() if p.Parent then p:Destroy() end end)
    end
end

local function shake(inst)
    local base = inst.Position
    task.spawn(function()
        for _ = 1, 6 do
            inst.Position = base + UDim2.new(0, math.random(-6, 6), 0, math.random(-6, 6))
            task.wait(0.03)
        end
        inst.Position = base
    end)
end

-- modal input: the gate owns the keyboard while open, so the character
-- should not walk under it. broken-editing executors (Madium) deliver
-- WASD to the game as well as the box, so focus alone does not stop
-- movement. PlayerModule controls where available, CAS sink otherwise.
-- runs in a spawned task: WaitForChild can block for seconds where
-- PlayerModule never appears (the "invisible intro" delay), and gate
-- startup must never wait on it. movement unlocks in the outro, which
-- always runs after this spawn has had its chance to block or enable
local gateControls = nil
local gateBlockBound = false
task.spawn(function()
    pcall(function()
        local PlayerModule = require(LocalPlayer.PlayerScripts:WaitForChild("PlayerModule", 2))
        gateControls = PlayerModule:GetControls()
        gateControls:Disable()
    end)
    if gateControls then return end
    local ok = pcall(function()
        game:GetService("ContextActionService"):BindActionAtPriority("FinWareGateBlock", function()
            return Enum.ContextActionResult.Sink
        end, false, 2147483647,
            Enum.PlayerActions.CharacterForward, Enum.PlayerActions.CharacterBackward,
            Enum.PlayerActions.CharacterLeft, Enum.PlayerActions.CharacterRight,
            Enum.PlayerActions.CharacterJump)
    end)
    gateBlockBound = ok == true
end)
local function restoreMovement()
    if gateControls then
        pcall(function() gateControls:Enable() end)
        gateControls = nil
    end
    if gateBlockBound then
        pcall(function()
            game:GetService("ContextActionService"):UnbindAction("FinWareGateBlock")
        end)
        gateBlockBound = false
    end
end

local animToken = 0

local function playIntro()
    animToken += 1
    -- smooth ease-out: fade in while sliding up into place, no bounce
    card.Size = UDim2.new(0, CARD_W, 0, CARD_H)
    card.Position = UDim2.new(0.5, 0, 0.5, 26)
    card.GroupTransparency = 1
    cardStroke.Transparency = 1
    body.Visible = true
    body.GroupTransparency = 0
    tween(card, { GroupTransparency = 0 }, 0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
    tween(card, { Position = UDim2.new(0.5, 0, 0.5, 10) }, 0.38, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
    tween(cardStroke, { Transparency = 0.45 }, 0.35, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
end

local function playOutro()
    animToken += 1
    local token = animToken
    restoreMovement()
    -- pop out: fade while sliding down, then destroy
    tween(card, { GroupTransparency = 1 }, 0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
    tween(card, { Position = UDim2.new(0.5, 0, 0.5, 26) }, 0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
    tween(cardStroke, { Transparency = 1 }, 0.28, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
    task.delay(0.3, function()
        if token == animToken and gui.Parent then gui:Destroy() end
    end)
end

local submitting = false
local handedOff = false
local function closeGate()
    genv.FINWARE_GATE_ACTIVE = false
    task.spawn(playOutro)
end

local function hosthandoff()
    if handedOff then return end
    systemToast("FinWare", "Loading Script, Please wait.", 10)
    task.wait(0.8)
    if not awaitHandshake() then
        -- Without a token the mint would be refused with SEC_NO_HANDSHAKE.
        -- keep the gate up and clear the latches so submit can be retried
        -- instead of forcing a full re-run
        genv.FINWARE_GATE_PUBLISHED = false
        genv.FINWARE_AUTHED = false
        submitting = false
        systemToast("FinWare", "Could not reach the key service. Try again.", 8)
        return
    end
    handedOff = true
    closeGate()
    task.wait(1.0)
    local started = runLinkedLoaders()
    if not started then
        systemToast("FinWare", "No linked script yet.", 5)
    end
end

exitBtn.MouseButton1Click:Connect(function()
    closeGate()
end)

submitGate = function()
    if submitting then return end
    local key = tostring(box.Text or ""):gsub("%s", "")
    if #key > 23 then key = string.sub(key, 1, 23) end
    if key == "" then
        sayGate("Invalid Key.", "Bad")
        shake(card)
        return
    end
    submitting = true
    sayGate("Authenticating...", "Accent")
    local passed, msg, info = validate(key)
    if not passed then
        submitting = false
        sayGate(msg or "Invalid Key.", "Bad")
        shake(card)
        return
    end
    if not gui.Parent then submitting = false; return end
    rememberExpiry(info)
    burst()
    writeSavedKey(key)
    publish(key, "validated")
    sayGate(expiryLabel(info) or "Key Valid.", "Accent")
    hosthandoff()
end

checkBtn.MouseButton1Click:Connect(submitGate)
box.FocusLost:Connect(function(enter)
    local hasText = tostring(box.Text or ""):gsub("%s", "") ~= ""
    if enter and hasText then submitGate() end
end)

getBtn.MouseButton1Click:Connect(function()
    if adBusy then return end
    adBusy = true
    task.spawn(function()
        local token = Http:GenerateGUID(false):gsub("%-", "")
        local url = GATE_URL .. "=" .. token
        if copyToClipboard(url) then
            sayStatus("Link Copied.", "Accent")
        else
            sayStatus("Open this link: " .. url, "Accent")
        end
        local deadline = os.clock() + 600
        while gui.Parent and os.clock() < deadline do
            local res = getJSON(url .. "/wait")
            if res and type(res.key) == "string" and res.key ~= "" then
                -- a manual submit already won; handing off again would run
                -- the loader twice
                if genv.FINWARE_GATE_PUBLISHED then break end
                if not gui.Parent then break end
                burst()
                writeSavedKey(res.key)
                publish(res.key, "key_received")
                box.Text = res.key
                sayStatus("Key received.", "Accent")
                hosthandoff()
                break
            end
            task.wait(1)
        end
        adBusy = false
    end)
end)

-- saved key autofill, same file format RUI used
local saved = readSavedKey()
if saved then box.Text = saved end

playIntro()

-- remembered toggle: submit right away, in parallel with the intro. a
-- failed auto-submit turns itself off so a dead key cannot loop forever
if autoSubmitOn and saved and saved ~= "" then
    task.spawn(function()
        submitGate()
        if not genv.FINWARE_GATE_PUBLISHED then
            autoSubmitOn = false
            writeAutoSubmit(false)
            refreshAutoToggle()
        end
    end)
end
