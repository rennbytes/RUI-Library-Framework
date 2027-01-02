-- RUI by ren (@wtf_renn)
-- my ui lib, dm if it breaks
-- v2.1 10/14, added servers tab + more themes
-- v2.2 11/30, about tab, header clock + discord card, customize autosave
-- v2.3 11/30, six more theme presets, card separators
-- v2.4 12/01, header key clock fed from the mint expiry
-- v2.5 12/01, own Config tab, rescanning config dropdown, loaded flags fire on lazy tabs
-- v2.5 12/01, per config rename, Prompt dialog with one text field, Confirm takes icons
-- v2.6 12/01, config folder per loaded script, dialog api takes any icon, FieldMax
-- v2.7 12/01, config scope stops using the window Title, same-named scripts claim -2 -3
-- v2.8 12/01, per window config folders, chunk name scope rung, auto-load star
-- v2.9 12/01, config actions moved under the list, saved opacity applied on start
-- v3.0 12/30, universal teleport queue survival, island self-heal, current FinWare card copy
-- v3.1 01/02, Customize moved into the bottom of Settings
--
-- every change to this file must be logged in RUI_CHANGELOG below (rendered on
-- the About tab, newest first). if a change is not in that table it did not ship

-- some execs remap the globals so GetService can get fiddled with, grab em up front
local cloneref = cloneref or clonereference or function(x)
    return x
end

local CoreGui = cloneref(game:GetService("CoreGui"))
local UserInputService = cloneref(game:GetService("UserInputService"))
local TweenService = cloneref(game:GetService("TweenService"))
local RunService = cloneref(game:GetService("RunService"))
local HttpService = cloneref(game:GetService("HttpService"))
local TextService = cloneref(game:GetService("TextService"))
local Players = cloneref(game:GetService("Players"))
local TeleportService = cloneref(game:GetService("TeleportService"))
local GuiService = cloneref(game:GetService("GuiService"))
local Workspace = cloneref(game:GetService("Workspace"))
local VirtualUser = cloneref(game:GetService("VirtualUser"))
local ContextActionService = cloneref(game:GetService("ContextActionService"))
local ContentProvider = cloneref(game:GetService("ContentProvider"))

-- bound while the key gate is up so movement/jump and the movement keys are sunk
local GATE_BLOCK_ACTION = "RUI_KeyGate_Block"
local GATE_BLOCK_KEYS = "RUI_KeyGate_BlockKeys"

-- kill last ui if we re-execute
if _G.__RUI_Cleanup then
    pcall(_G.__RUI_Cleanup)
end
if _G.__PremiumUI_Cleanup then -- old name, keep checking so old execs still cleanup
    pcall(_G.__PremiumUI_Cleanup)
end

local LocalPlayer = Players.LocalPlayer

-- phone check, sizes get fixed later too
local isConsole = GuiService:IsTenFootInterface()
local isTouch = UserInputService.TouchEnabled
local isMobile = isTouch and not isConsole

local ProtectGui = protectgui or (syn and syn.protect_gui) or function() end
local GetHui = gethui or function() return CoreGui end
-- display-order base near int32 max: with a gethui/CoreGui parent this keeps
-- the ui interactable while the esc menu is open (same trick as the dumper).
-- relative stacking is preserved by offsets from this base
local RUI_ORDER_BASE = 2147480000

-- tracks connections + guis so unload actually cleans up
local cons = {}
local function track(x)
    table.insert(cons, x)
    return x
end

-- destructive actions look the same on every theme so they read as destructive
local DANGER = Color3.fromRGB(235, 90, 90)

-- brand mark for the discord card
local FINWARE_LOGO = "rbxassetid://103866974683905"
-- wide hub artwork for the discord card banner
local FINWARE_HUB_BANNER = "rbxassetid://108918879770230"

-- toggle paint fns, so SetTheme can refresh them (declared up here
-- cause Theme is defined before Library)
local toggleRefresh = {}

-- icons here keep their colour when the theme changes, used for preset swatches
-- and variant icons that are meant to stay fixed
local staticIconColors = {}

-- helpers (make stuff, tween, http)
local function mk(className, props)
    local i = Instance.new(className)
    for k, v in pairs(props or {}) do
        i[k] = v
    end
    if i:IsA("TextLabel") or i:IsA("TextButton") then
        i.TextStrokeTransparency = 1
    end
    return i
end

local function addShadow(parent, transparency, radius)
    transparency = transparency or 0.5
    radius = radius or 15
    local s = mk("ImageLabel", {
        Name = "Shadow",
        Parent = parent,
        AnchorPoint = Vector2.new(0.5, 0.5),
        BackgroundTransparency = 1,
        Position = UDim2.new(0.5, 0, 0.5, 2),
        Size = UDim2.new(1, radius * 2, 1, radius * 2),
        ZIndex = parent.ZIndex - 1,
        Image = "rbxassetid://13192868549",
        ImageColor3 = Color3.new(0, 0, 0),
        ImageTransparency = transparency,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = Rect.new(256, 256, 256, 256)
    })
    return s
end

local function tween(obj, props, time, style, dir)
    time = time or 0.2
    style = style or Enum.EasingStyle.Quad
    dir = dir or Enum.EasingDirection.Out
    local tw = TweenService:Create(obj, TweenInfo.new(time, style, dir), props)
    tw:Play()
    return tw
end

-- shared touch tracking: a tap only counts if the finger didn't drag.
-- same slop idea as the FAB so the whole ui behaves the same on mobile.
local TOUCH_TAP_SLOP = 10
local touchStartPos = nil
local touchMoved = false
local tapOnRelease = {}

local function touchDragged()
    return touchMoved
end

track(UserInputService.InputBegan:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.Touch then
        touchStartPos = input.Position
        touchMoved = false
    elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
        -- a mouse press clears it so a prior touch drag cant block a click
        touchStartPos = nil
        touchMoved = false
    end
end))

track(UserInputService.InputChanged:Connect(function(input)
    if input.UserInputType == Enum.UserInputType.Touch and touchStartPos then
        if (input.Position - touchStartPos).Magnitude > TOUCH_TAP_SLOP then
            touchMoved = true
        end
    end
end))

track(UserInputService.InputEnded:Connect(function(input)
    local cb = tapOnRelease[input]
    if cb then
        tapOnRelease[input] = nil
        if not touchMoved then
            cb()
        end
    end
end))

-- mouse fires on press (desktop feel), touch waits for a clean release
local function bindTap(gui, callback)
    track(gui.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 then
            callback()
        elseif input.UserInputType == Enum.UserInputType.Touch then
            tapOnRelease[input] = callback
        end
    end))
end

local function httpGet(url)
    if request then
        local r = request({Url = url, Method = "GET"})
        if r and (r.Body or r.body) then return r.Body or r.body end
    elseif http_request then
        local r = http_request({Url = url, Method = "GET"})
        if r and (r.Body or r.body) then return r.Body or r.body end
    elseif syn and syn.request then
        local r = syn.request({Url = url, Method = "GET"})
        if r and (r.Body or r.body) then return r.Body or r.body end
    end
    return HttpService:GetAsync(url)
end

-- default theme, initial value and the reset button both use this
local DEFAULT_THEME = "FinWare"

-- executor clipboards are a grab bag, try the common ones
local function copyToClipboard(s)
    s = tostring(s or "")
    if setclipboard then setclipboard(s) return true end
    if toclipboard then toclipboard(s) return true end
    if syn and syn.set_clipboard then syn.set_clipboard(s) return true end
    if syn and syn.clipboard and syn.clipboard.set then syn.clipboard.set(s) return true end
    return false
end

-- executors differ on raising a url: try a browser call, fall back to the
-- clipboard so a click never does nothing
local function openExternalLink(link)
    link = tostring(link or "")
    if link == "" then return false end
    local opened = false
    pcall(function()
        if type(openbrowser) == "function" then
            openbrowser(link)
            opened = true
        elseif type(openurl) == "function" then
            openurl(link)
            opened = true
        end
    end)
    if opened then return "browser" end
    if copyToClipboard(link) then return "clip" end
    return "failed"
end

-- themes, add more if u want
local Theme = {
    Themes = {
        Dark = {
            Background = Color3.fromRGB(15, 15, 20),
            Container = Color3.fromRGB(24, 24, 32),
            Section = Color3.fromRGB(20, 20, 28),
            Border = Color3.fromRGB(40, 40, 50),
            Accent = Color3.fromRGB(220, 220, 230),
            Text = Color3.fromRGB(255, 255, 255),
            SubText = Color3.fromRGB(170, 170, 185),
            Hover = Color3.fromRGB(32, 32, 42),
            Click = Color3.fromRGB(18, 18, 24),
            Notification = Color3.fromRGB(25, 25, 35),
            Shadow = Color3.fromRGB(0, 0, 0)
        },
        Light = {
            Background = Color3.fromRGB(235, 235, 240),
            Container = Color3.fromRGB(220, 220, 228),
            Section = Color3.fromRGB(225, 225, 232),
            Border = Color3.fromRGB(200, 200, 210),
            Accent = Color3.fromRGB(40, 60, 100),
            Text = Color3.fromRGB(20, 20, 30),
            SubText = Color3.fromRGB(100, 100, 115),
            Hover = Color3.fromRGB(210, 210, 218),
            Click = Color3.fromRGB(200, 200, 208),
            Notification = Color3.fromRGB(215, 215, 222),
            Shadow = Color3.fromRGB(0, 0, 0)
        },
        -- palette sampled from the FinWare mark: deep navy body, brighter
        -- blue panels, cyan glow accent, pale rim-light text
        FinWare = {
            Background = Color3.fromRGB(13, 20, 38),
            Container = Color3.fromRGB(21, 32, 58),
            Section = Color3.fromRGB(16, 25, 46),
            Border = Color3.fromRGB(36, 54, 92),
            Accent = Color3.fromRGB(79, 195, 255),
            Text = Color3.fromRGB(234, 242, 255),
            SubText = Color3.fromRGB(159, 180, 212),
            Hover = Color3.fromRGB(27, 41, 72),
            Click = Color3.fromRGB(10, 16, 30),
            Notification = Color3.fromRGB(23, 35, 62),
            Shadow = Color3.fromRGB(0, 0, 0)
        },
        Forest = {
            Background = Color3.fromRGB(12, 20, 14),
            Container = Color3.fromRGB(20, 30, 22),
            Section = Color3.fromRGB(16, 24, 18),
            Border = Color3.fromRGB(38, 50, 40),
            Accent = Color3.fromRGB(90, 215, 110),
            Text = Color3.fromRGB(255, 255, 255),
            SubText = Color3.fromRGB(175, 195, 180),
            Hover = Color3.fromRGB(28, 40, 30),
            Click = Color3.fromRGB(14, 22, 16),
            Notification = Color3.fromRGB(22, 32, 24),
            Shadow = Color3.fromRGB(0, 0, 0)
        },
        Ruby = {
            Background = Color3.fromRGB(20, 12, 12),
            Container = Color3.fromRGB(32, 18, 18),
            Section = Color3.fromRGB(28, 14, 14),
            Border = Color3.fromRGB(55, 35, 35),
            Accent = Color3.fromRGB(255, 85, 85),
            Text = Color3.fromRGB(255, 255, 255),
            SubText = Color3.fromRGB(205, 170, 170),
            Hover = Color3.fromRGB(42, 26, 26),
            Click = Color3.fromRGB(24, 12, 12),
            Notification = Color3.fromRGB(35, 20, 20),
            Shadow = Color3.fromRGB(0, 0, 0)
        },
        Ocean = {
            Background = Color3.fromRGB(8, 18, 26),
            Container = Color3.fromRGB(14, 28, 38),
            Section = Color3.fromRGB(10, 22, 32),
            Border = Color3.fromRGB(28, 50, 65),
            Accent = Color3.fromRGB(90, 215, 235),
            Text = Color3.fromRGB(235, 250, 255),
            SubText = Color3.fromRGB(165, 210, 220),
            Hover = Color3.fromRGB(20, 38, 50),
            Click = Color3.fromRGB(8, 20, 30),
            Notification = Color3.fromRGB(16, 32, 44),
            Shadow = Color3.fromRGB(0, 0, 0)
        },
        Ember = {
            Background = Color3.fromRGB(14, 10, 9),
            Container = Color3.fromRGB(26, 18, 15),
            Section = Color3.fromRGB(20, 14, 12),
            Border = Color3.fromRGB(48, 32, 26),
            Accent = Color3.fromRGB(255, 138, 60),
            Text = Color3.fromRGB(255, 246, 240),
            SubText = Color3.fromRGB(200, 168, 152),
            Hover = Color3.fromRGB(36, 24, 20),
            Click = Color3.fromRGB(16, 11, 10),
            Notification = Color3.fromRGB(28, 19, 16),
            Shadow = Color3.fromRGB(0, 0, 0)
        },
        Vaporwave = {
            Background = Color3.fromRGB(20, 12, 32),
            Container = Color3.fromRGB(32, 20, 48),
            Section = Color3.fromRGB(26, 16, 40),
            Border = Color3.fromRGB(62, 40, 86),
            Accent = Color3.fromRGB(255, 110, 220),
            Text = Color3.fromRGB(250, 240, 255),
            SubText = Color3.fromRGB(190, 168, 220),
            Hover = Color3.fromRGB(42, 26, 60),
            Click = Color3.fromRGB(24, 14, 36),
            Notification = Color3.fromRGB(34, 22, 50),
            Shadow = Color3.fromRGB(0, 0, 0)
        },
        Mint = {
            Background = Color3.fromRGB(232, 242, 238),
            Container = Color3.fromRGB(216, 232, 226),
            Section = Color3.fromRGB(224, 238, 232),
            Border = Color3.fromRGB(190, 212, 204),
            Accent = Color3.fromRGB(26, 140, 110),
            Text = Color3.fromRGB(18, 32, 28),
            SubText = Color3.fromRGB(96, 120, 112),
            Hover = Color3.fromRGB(206, 226, 218),
            Click = Color3.fromRGB(198, 220, 212),
            Notification = Color3.fromRGB(212, 230, 224),
            Shadow = Color3.fromRGB(0, 0, 0)
        },
        Cyber = {
            Background = Color3.fromRGB(8, 12, 10),
            Container = Color3.fromRGB(16, 24, 20),
            Section = Color3.fromRGB(12, 18, 16),
            Border = Color3.fromRGB(32, 52, 42),
            Accent = Color3.fromRGB(170, 255, 80),
            Text = Color3.fromRGB(240, 255, 240),
            SubText = Color3.fromRGB(160, 190, 165),
            Hover = Color3.fromRGB(22, 34, 26),
            Click = Color3.fromRGB(8, 14, 10),
            Notification = Color3.fromRGB(16, 26, 20),
            Shadow = Color3.fromRGB(0, 0, 0)
        },
        Sakura = {
            Background = Color3.fromRGB(250, 240, 244),
            Container = Color3.fromRGB(244, 226, 234),
            Section = Color3.fromRGB(247, 234, 240),
            Border = Color3.fromRGB(226, 200, 210),
            Accent = Color3.fromRGB(240, 120, 165),
            Text = Color3.fromRGB(48, 24, 34),
            SubText = Color3.fromRGB(140, 110, 120),
            Hover = Color3.fromRGB(240, 220, 230),
            Click = Color3.fromRGB(236, 214, 226),
            Notification = Color3.fromRGB(245, 230, 238),
            Shadow = Color3.fromRGB(0, 0, 0)
        },
        Slate = {
            Background = Color3.fromRGB(18, 20, 24),
            Container = Color3.fromRGB(28, 31, 37),
            Section = Color3.fromRGB(23, 26, 31),
            Border = Color3.fromRGB(46, 50, 58),
            Accent = Color3.fromRGB(240, 180, 90),
            Text = Color3.fromRGB(240, 242, 246),
            SubText = Color3.fromRGB(150, 158, 170),
            Hover = Color3.fromRGB(36, 40, 47),
            Click = Color3.fromRGB(20, 23, 27),
            Notification = Color3.fromRGB(30, 33, 40),
            Shadow = Color3.fromRGB(0, 0, 0)
        },
    },
    CurrentTheme = DEFAULT_THEME,
    themed = {}
}
Theme.Themes.Default = Theme.Themes[Theme.CurrentTheme]

-- the bar the default tabs draw between two sections. home and about call it too so
-- every tab breaks its cards the same way
local function addCardSeparator(parent, order)
    local sep = mk("Frame", {
        Parent = parent,
        Size = UDim2.new(1, -20, 0, 4),
        BackgroundTransparency = 0,
        BorderSizePixel = 0,
        LayoutOrder = order
    })
    Theme:Register(sep, "BackgroundColor3", "Accent")
    mk("UICorner", {Parent = sep, CornerRadius = UDim.new(1, 0)})
    addShadow(sep, 0.5, 4)
    return sep
end

function Theme:Register(instance, property, themeKey)
    local count = #self.themed
    for i = count, 1, -1 do
        local obj = self.themed[i]
        if not obj.Instance or not obj.Instance.Parent then
            table.remove(self.themed, i)
        elseif obj.Instance == instance and obj.Property == property then
            obj.Key = themeKey
            instance[property] = self.Themes[self.CurrentTheme][themeKey]
            return
        end
    end
    table.insert(self.themed, { Instance = instance, Property = property, Key = themeKey })
    if instance and instance.Parent then
        instance[property] = self.Themes[self.CurrentTheme][themeKey]
    end
end

function Theme:UpdateTheme()
    local theme = self.Themes[self.CurrentTheme]
    local i = 1
    while i <= #self.themed do
        local obj = self.themed[i]
        if obj and obj.Instance and obj.Instance.Parent then
            obj.Instance[obj.Property] = theme[obj.Key]
            i = i + 1
        else
            table.remove(self.themed, i)
        end
    end
end

function Theme:SetTheme(name)
    if not self.Themes[name] then
        return false
    end
    if self.CurrentTheme == name then
        return true
    end
    self.CurrentTheme = name
    self.Themes.Default = self.Themes[name]
    self:UpdateTheme()
    -- fixed-colour icons get pushed back after the normal themed objects
    for icon, col in pairs(staticIconColors) do
        if icon and icon.Parent then
            icon.ImageColor3 = col
        else
            staticIconColors[icon] = nil
        end
    end
    for _, fn in ipairs(toggleRefresh) do
        pcall(fn, false)
    end
    return true
end

-- lucide icons, public assets from Footagesus' pack. swap any of these through
-- RUI:SetIcon(name, id) when u upload ur own sheet or individual decals
local ICONS = {
    key = "rbxassetid://96510194465420",
    keyRound = "rbxassetid://83619031955390",
    copy = "rbxassetid://78979572434545",
    bot = "rbxassetid://80451686744860",
    leaf = "rbxassetid://119951075637174",
    gem = "rbxassetid://112904952151156",
    ["rotate-cw"] = "rbxassetid://84183336178654",
    shuffle = "rbxassetid://132382786975101",
    ["arrow-down-up"] = "rbxassetid://85780258549577",
    logout = "rbxassetid://84895399304975",
    arrowRight = "rbxassetid://113692007244654",
    chevronDown = "rbxassetid://134243273101015",
    discord = "rbxassetid://127255077587058",
    info = "rbxassetid://124560466474914",
    sparkles = "rbxassetid://138635884129147",
    warning = "rbxassetid://125920361880643",
    error = "rbxassetid://76821953846248",
    success = "rbxassetid://93202927221730",
    check = "rbxassetid://93898873302694",
    home = "rbxassetid://98755624629571",
    server = "rbxassetid://92188766517878",
    settings = "rbxassetid://80758916183665",
    palette = "rbxassetid://86350350950064",
    search = "rbxassetid://121018724060431",
    refresh = "rbxassetid://138133190015277",
    bell = "rbxassetid://97392696311902",
    lock = "rbxassetid://134724289526879",
    user = "rbxassetid://81589895647169",
    users = "rbxassetid://115398113982385",
    sliders = "rbxassetid://85538382643347",
    keyboard = "rbxassetid://121474456068237",
    text = "rbxassetid://133543553793564",
    list = "rbxassetid://113179976918783",
    shield = "rbxassetid://87354736164608",
    file = "rbxassetid://90496405707281",
    folder = "rbxassetid://80846616596607",
    bolt = "rbxassetid://102881251417484",
    star = "rbxassetid://136141469398409",
    link = "rbxassetid://131607023382430",
    globe = "rbxassetid://114238209622913",
    boxes = "rbxassetid://136372617578355",
    ["log-out"] = "rbxassetid://84895399304975",
    ["refresh-cw"] = "rbxassetid://138133190015277",
-- larger lucide set, exposed so scripts can grab any of these by name
    ["activity"] = "rbxassetid://94212016861936",
    ["anchor"] = "rbxassetid://92181172123618",
    ["archive"] = "rbxassetid://122180020814574",
    ["arrow-down"] = "rbxassetid://98764963621439",
    ["arrow-down-left"] = "rbxassetid://102899325237364",
    ["arrow-down-right"] = "rbxassetid://123109928624974",
    ["arrow-left"] = "rbxassetid://102531941843733",
    ["arrow-right"] = "rbxassetid://113692007244654",
    ["arrow-up"] = "rbxassetid://89282378235317",
    ["arrow-up-down"] = "rbxassetid://81019887641527",
    ["arrow-up-left"] = "rbxassetid://123490598231261",
    ["arrow-up-right"] = "rbxassetid://129280608535523",
    ["at-sign"] = "rbxassetid://79059152889146",
    ["award"] = "rbxassetid://132740088158419",
    ["badge-alert"] = "rbxassetid://101829200081951",
    ["badge-check"] = "rbxassetid://76078495178149",
    ["badge-info"] = "rbxassetid://131995373201472",
    ["badge-x"] = "rbxassetid://122931434733842",
    ["ban"] = "rbxassetid://90767043015246",
    ["banknote"] = "rbxassetid://104840231536668",
    ["barcode"] = "rbxassetid://118473018143689",
    ["bell-off"] = "rbxassetid://78560046118930",
    ["bell-ring"] = "rbxassetid://94612128913941",
    ["between-horizontal-start"] = "rbxassetid://76112384929846",
    ["bike"] = "rbxassetid://102930322246035",
    ["bluetooth"] = "rbxassetid://90506573139443",
    ["book"] = "rbxassetid://125383279695672",
    ["bookmark"] = "rbxassetid://121093149326239",
    ["briefcase"] = "rbxassetid://96754188164225",
    ["briefcase-business"] = "rbxassetid://129135125207283",
    ["briefcase-medical"] = "rbxassetid://119917756334087",
    ["brush"] = "rbxassetid://127035535799640",
    ["building-2"] = "rbxassetid://77873775611951",
    ["bus"] = "rbxassetid://133798469717463",
    ["calendar"] = "rbxassetid://114792700814035",
    ["calendar-check"] = "rbxassetid://71551019465748",
    ["calendar-days"] = "rbxassetid://99072017568595",
    ["calendar-plus"] = "rbxassetid://125266115249843",
    ["calendar-x"] = "rbxassetid://106703374806500",
    ["camera"] = "rbxassetid://79950339943067",
    ["camera-off"] = "rbxassetid://81057636835256",
    ["car"] = "rbxassetid://121065933462582",
    ["check-check"] = "rbxassetid://95183312173858",
    ["chevron-first"] = "rbxassetid://105243363790238",
    ["chevron-last"] = "rbxassetid://89268452603731",
    ["chevrons-down"] = "rbxassetid://100524612205956",
    ["chevrons-left"] = "rbxassetid://82617201744347",
    ["chevrons-right"] = "rbxassetid://139121276490483",
    ["chevrons-up"] = "rbxassetid://100467452364672",
    ["circle-alert"] = "rbxassetid://83898160590116",
    ["circle-check"] = "rbxassetid://85262178816537",
    ["circle-check-big"] = "rbxassetid://93202927221730",
    ["circle-dot"] = "rbxassetid://82947033619201",
    ["circle-minus"] = "rbxassetid://133556159576809",
    ["circle-pause"] = "rbxassetid://139337739700879",
    ["circle-play"] = "rbxassetid://120408917249739",
    ["circle-plus"] = "rbxassetid://113157136350384",
    ["circle-slash"] = "rbxassetid://125206439913049",
    ["circle-stop"] = "rbxassetid://87400503942659",
    ["circle-x"] = "rbxassetid://76821953846248",
    ["clipboard"] = "rbxassetid://89601995828423",
    ["clipboard-check"] = "rbxassetid://92649798577170",
    ["clock"] = "rbxassetid://121808839832144",
    ["cloud"] = "rbxassetid://121226497050352",
    ["cloud-rain"] = "rbxassetid://105547081967408",
    ["cloud-snow"] = "rbxassetid://72307126270226",
    ["coins"] = "rbxassetid://116510979641930",
    ["compass"] = "rbxassetid://115123411028382",
    ["contact"] = "rbxassetid://75868297719012",
    ["contact-round"] = "rbxassetid://71907624112229",
    ["copy-plus"] = "rbxassetid://113618379616952",
    ["corner-down-right"] = "rbxassetid://86512767702085",
    ["corner-up-left"] = "rbxassetid://84669279763024",
    ["cpu"] = "rbxassetid://77549309870247",
    ["credit-card"] = "rbxassetid://99163352872346",
    ["crosshair"] = "rbxassetid://134242818164054",
    ["crown"] = "rbxassetid://127843403295538",
    ["database"] = "rbxassetid://126791525623846",
    ["dice-1"] = "rbxassetid://112650149591038",
    ["dice-2"] = "rbxassetid://112278274566793",
    ["dice-5"] = "rbxassetid://72768312430593",
    ["download"] = "rbxassetid://134814648082393",
    ["drill"] = "rbxassetid://108644821412796",
    ["droplet"] = "rbxassetid://100597455015098",
    ["droplets"] = "rbxassetid://140111846025180",
    ["dumbbell"] = "rbxassetid://80277236776212",
    ["equal"] = "rbxassetid://123467780715624",
    ["eraser"] = "rbxassetid://133957773112410",
    ["expand"] = "rbxassetid://137492887754537",
    ["eye"] = "rbxassetid://100033680381365",
    ["eye-closed"] = "rbxassetid://111063268625789",
    ["eye-off"] = "rbxassetid://135928786788378",
    ["factory"] = "rbxassetid://102170024318039",
    ["file-check"] = "rbxassetid://82604001452455",
    ["file-code"] = "rbxassetid://130978036895504",
    ["file-input"] = "rbxassetid://124728604166044",
    ["file-minus"] = "rbxassetid://111014798459222",
    ["file-output"] = "rbxassetid://92146832572911",
    ["file-plus"] = "rbxassetid://78881710800060",
    ["file-symlink"] = "rbxassetid://91865722036510",
    ["file-text"] = "rbxassetid://90496405707281",
    ["file-x"] = "rbxassetid://107333775515154",
    ["files"] = "rbxassetid://102806336233202",
    ["film"] = "rbxassetid://120978945609706",
    ["flag"] = "rbxassetid://78183383236196",
    ["flame"] = "rbxassetid://98218034436456",
    ["folder-check"] = "rbxassetid://128492920904557",
    ["folder-minus"] = "rbxassetid://85648718999010",
    ["folder-open"] = "rbxassetid://76018996254888",
    ["folder-plus"] = "rbxassetid://91865663406119",
    ["folder-symlink"] = "rbxassetid://127485747227189",
    ["folder-x"] = "rbxassetid://91699618247635",
    ["fuel"] = "rbxassetid://106447647274511",
    ["fullscreen"] = "rbxassetid://77793665526178",
    ["funnel"] = "rbxassetid://108829540827529",
    ["gamepad-2"] = "rbxassetid://92483947987410",
    ["gift"] = "rbxassetid://109855212076373",
    ["graduation-cap"] = "rbxassetid://93771896340220",
    ["grip"] = "rbxassetid://109058783556768",
    ["grip-vertical"] = "rbxassetid://137183678565296",
    ["hammer"] = "rbxassetid://83545120140895",
    ["hand"] = "rbxassetid://130703864968637",
    ["hard-drive"] = "rbxassetid://88183305858463",
    ["hash"] = "rbxassetid://82890331678520",
    ["heart"] = "rbxassetid://116559368303288",
    ["heart-handshake"] = "rbxassetid://111483078692002",
    ["heart-pulse"] = "rbxassetid://129352925579546",
    ["highlighter"] = "rbxassetid://77411555641113",
    ["hourglass"] = "rbxassetid://86160434939203",
    ["image"] = "rbxassetid://112751259236831",
    ["image-down"] = "rbxassetid://78972295741235",
    ["image-plus"] = "rbxassetid://70391970623917",
    ["image-up"] = "rbxassetid://126610009605241",
    ["joystick"] = "rbxassetid://99416790224739",
    ["key-round"] = "rbxassetid://83619031955390",
    ["laptop"] = "rbxassetid://111387063244975",
    ["layout-dashboard"] = "rbxassetid://139929981863901",
    ["layout-grid"] = "rbxassetid://81344910161871",
    ["layout-list"] = "rbxassetid://87462136296578",
    ["library"] = "rbxassetid://114334671982047",
    ["link-2"] = "rbxassetid://86072351557466",
    ["list-check"] = "rbxassetid://72374358471156",
    ["list-filter"] = "rbxassetid://103321376129527",
    ["list-todo"] = "rbxassetid://132980603752108",
    ["lock-open"] = "rbxassetid://93597915325122",
    ["mail"] = "rbxassetid://103945161245599",
    ["mail-minus"] = "rbxassetid://81989813236553",
    ["mail-open"] = "rbxassetid://122785416858638",
    ["mail-plus"] = "rbxassetid://104886401588341",
    ["map"] = "rbxassetid://95107167260947",
    ["map-pin"] = "rbxassetid://84279202219901",
    ["maximize"] = "rbxassetid://76045941763188",
    ["medal"] = "rbxassetid://79016002264450",
    ["menu"] = "rbxassetid://77021539815611",
    ["message-circle"] = "rbxassetid://127255077587058",
    ["message-circle-heart"] = "rbxassetid://101990756073677",
    ["message-circle-more"] = "rbxassetid://92856823884663",
    ["message-square"] = "rbxassetid://83881670383280",
    ["message-square-dashed"] = "rbxassetid://107653455516238",
    ["message-square-plus"] = "rbxassetid://76934450256199",
    ["minimize"] = "rbxassetid://121304296213645",
    ["minus"] = "rbxassetid://118026365011536",
    ["monitor"] = "rbxassetid://72664649203050",
    ["monitor-off"] = "rbxassetid://74395526657953",
    ["moon"] = "rbxassetid://83380517901735",
    ["mouse-pointer-2"] = "rbxassetid://117093892862228",
    ["move"] = "rbxassetid://116138709011735",
    ["move-down"] = "rbxassetid://70510115135583",
    ["move-left"] = "rbxassetid://137614740247980",
    ["move-right"] = "rbxassetid://132455779472989",
    ["move-up"] = "rbxassetid://84505444262658",
    ["music"] = "rbxassetid://113343203848535",
    ["music-2"] = "rbxassetid://134397426600888",
    ["navigation"] = "rbxassetid://79308213542922",
    ["octagon-alert"] = "rbxassetid://140438367956051",
    ["octagon-x"] = "rbxassetid://90498161006311",
    ["paintbrush"] = "rbxassetid://125572663700289",
    ["panel-bottom"] = "rbxassetid://132127145048511",
    ["panel-left"] = "rbxassetid://97419752870313",
    ["panel-right"] = "rbxassetid://116365035443156",
    ["panel-top"] = "rbxassetid://75838479462875",
    ["paperclip"] = "rbxassetid://92088291163453",
    ["pause"] = "rbxassetid://74873705394436",
    ["pen"] = "rbxassetid://72037878096321",
    ["pencil"] = "rbxassetid://137986121120732",
    ["phone"] = "rbxassetid://128804946640049",
    ["phone-call"] = "rbxassetid://70555587592860",
    ["phone-off"] = "rbxassetid://133318623553383",
    ["pill"] = "rbxassetid://73280534813448",
    ["pin"] = "rbxassetid://120978111007514",
    ["pin-off"] = "rbxassetid://127696372451750",
    ["plane"] = "rbxassetid://126985561580989",
    ["play"] = "rbxassetid://135609604299893",
    ["plus"] = "rbxassetid://111774323017047",
    ["pointer"] = "rbxassetid://92615117311099",
    ["printer"] = "rbxassetid://76080649734247",
    ["projector"] = "rbxassetid://103281856385283",
    ["qr-code"] = "rbxassetid://105329945723350",
    ["receipt"] = "rbxassetid://77877895901792",
    ["redo-2"] = "rbxassetid://70451039017914",
    ["repeat"] = "rbxassetid://121886242955173",
    ["repeat-1"] = "rbxassetid://130144534857095",
    ["rocket"] = "rbxassetid://87412317685854",
    ["rotate-ccw"] = "rbxassetid://110116685948665",
    ["route"] = "rbxassetid://89968303228953",
    ["save"] = "rbxassetid://126116963775616",
    ["scan"] = "rbxassetid://123104789658180",
    ["scan-line"] = "rbxassetid://126544908146540",
    ["school"] = "rbxassetid://76351530290068",
    ["scissors"] = "rbxassetid://118665510911274",
    ["search-x"] = "rbxassetid://137319957522951",
    ["send"] = "rbxassetid://127751956873796",
    ["settings-2"] = "rbxassetid://135684703553372",
    ["shield-alert"] = "rbxassetid://114995877719925",
    ["shield-check"] = "rbxassetid://87354736164608",
    ["shield-x"] = "rbxassetid://73370117343811",
    ["ship"] = "rbxassetid://83995100553930",
    ["shopping-bag"] = "rbxassetid://71885477293226",
    ["shopping-basket"] = "rbxassetid://138646411956433",
    ["shopping-cart"] = "rbxassetid://128420521375441",
    ["shrink"] = "rbxassetid://90953687918880",
    ["sliders-horizontal"] = "rbxassetid://85538382643347",
    ["sliders-vertical"] = "rbxassetid://101190569086853",
    ["smartphone"] = "rbxassetid://96623008834511",
    ["snowflake"] = "rbxassetid://101235206534566",
    ["square"] = "rbxassetid://86304921356806",
    ["square-check"] = "rbxassetid://134682053539509",
    ["star-off"] = "rbxassetid://75742832732503",
    ["stethoscope"] = "rbxassetid://122331031702148",
    ["store"] = "rbxassetid://90338129673705",
    ["sun"] = "rbxassetid://110150589884127",
    ["syringe"] = "rbxassetid://123891270479254",
    ["tablet"] = "rbxassetid://128403991264386",
    ["tag"] = "rbxassetid://129104970103940",
    ["tags"] = "rbxassetid://107179263080798",
    ["target"] = "rbxassetid://87563802520297",
    ["thermometer"] = "rbxassetid://106546011492311",
    ["timer"] = "rbxassetid://85473888890506",
    ["toggle-left"] = "rbxassetid://85887872573050",
    ["toggle-right"] = "rbxassetid://90411952142550",
    ["trash"] = "rbxassetid://106723740584310",
    ["trash-2"] = "rbxassetid://109843431391323",
    ["triangle-alert"] = "rbxassetid://125920361880643",
    ["trophy"] = "rbxassetid://131545003268773",
    ["truck"] = "rbxassetid://86662707764771",
    ["umbrella"] = "rbxassetid://127502210274589",
    ["undo-2"] = "rbxassetid://113885292059932",
    ["university"] = "rbxassetid://84652528263642",
    ["unlink"] = "rbxassetid://139835795227752",
    ["upload"] = "rbxassetid://138212042425501",
    ["user-check"] = "rbxassetid://81775205032725",
    ["user-minus"] = "rbxassetid://126976941957511",
    ["user-plus"] = "rbxassetid://118514469915884",
    ["user-round"] = "rbxassetid://136485052187963",
    ["user-x"] = "rbxassetid://139748155894754",
    ["video"] = "rbxassetid://107587444636945",
    ["video-off"] = "rbxassetid://132239189859305",
    ["volume-1"] = "rbxassetid://98514588731639",
    ["volume-2"] = "rbxassetid://89344380902620",
    ["volume-x"] = "rbxassetid://139252359189540",
    ["vote"] = "rbxassetid://89409762851246",
    ["wallet"] = "rbxassetid://132331555762628",
    ["wand-sparkles"] = "rbxassetid://82546429942392",
    ["webcam"] = "rbxassetid://104148487911129",
    ["wifi"] = "rbxassetid://104669375183960",
    ["wifi-off"] = "rbxassetid://74113634330106",
    ["wind"] = "rbxassetid://114551690399915",
    ["wrench"] = "rbxassetid://112148279212860",
    ["x"] = "rbxassetid://110786993356448",
    ["zap"] = "rbxassetid://130551565616516",
    ["zap-off"] = "rbxassetid://81385483183652",
    ["zoom-in"] = "rbxassetid://127956924984803",
    ["zoom-out"] = "rbxassetid://108334162607319",
}

-- wider artwork (game banners etc) lives here so it can be reused by name
local IMAGES = {}

local function imageId(name)
    if not name then return nil end
    local s = tostring(name)
    -- rbxassetid and Roblox CDN URLs are both passed through. a CDN URL may not
    -- render on every executor, so banners keep their icon behind the image.
    if s:sub(1, 12) == "rbxassetid://" or s:match("^https?://") then return s end
    return IMAGES[name] or ICONS[name]
end

-- resolves anything the lib accepts where an icon goes: a name from ICONS, a
-- name registered with AddIcons/AddImages, a raw rbxassetid:// or http url, or
-- a sheet table {Image = id, Offset = Vector2, Size = Vector2}. one resolver
-- so a dialog, an element and a tab header all take the same references
local function iconSpec(ref)
    if type(ref) == "table" then
        if type(ref.Image) == "string" and ref.Image ~= "" then return ref end
        return nil
    end
    if type(ref) ~= "string" or ref == "" then return nil end
    local spec = ICONS[ref] or IMAGES[ref]
    if spec ~= nil then return spec end
    if ref:sub(1, 12) == "rbxassetid://" or ref:match("^https?://") then return ref end
    return nil
end

-- makes an ImageLabel from anything iconSpec accepts. unknown refs return nil,
-- so a typo draws nothing instead of erroring
local function mkIcon(name, parent, size, themeKey, props)
    local id = iconSpec(name)
    if not id then return nil end
    local isSheet = type(id) == "table"
    local image = isSheet and id.Image or id
    local iconProps = {
        Parent = parent,
        Size = UDim2.new(0, size, 0, size),
        BackgroundTransparency = 1,
        Image = image,
        ScaleType = Enum.ScaleType.Fit,
        ImageColor3 = Theme.Themes.Default[themeKey or "Text"],
        ImageTransparency = 0
    }
    -- nil is not a valid value for these, only set them for sprite sheet icons
    if isSheet and id.Offset then
        iconProps.ImageRectOffset = id.Offset
    end
    if isSheet and id.Size then
        iconProps.ImageRectSize = id.Size
    end
    local img = mk("ImageLabel", iconProps)
    for k, v in pairs(props or {}) do
        img[k] = v
    end
    if themeKey and Theme.Themes.Default[themeKey] then
        Theme:Register(img, "ImageColor3", themeKey)
    end
    return img
end

-- keep an icon's colour through theme switches
local function pinIconColor(icon, color)
    if not icon then return end
    icon.ImageColor3 = color
    staticIconColors[icon] = color
end

local function unpinIconColor(icon)
    if not icon then return end
    staticIconColors[icon] = nil
end

-- only one thing drags at a time, the topbar and the bottom bar both move the
-- window so without this they fight each other
local activeDrag = nil

-- most recently clicked window sits on top of the others
local topOrder = 0
-- ring within a small band: every click raises a window, but the order
-- must never climb past the modal (+4000) or notifs (+5000) layers or
-- dialogs start rendering UNDER the main ui. 100 slots is plenty for
-- relative window stacking and can never overflow.
local function bringToFront(g)
    topOrder = topOrder % 100 + 1
    g.DisplayOrder = RUI_ORDER_BASE + topOrder
end

-- set while a keybind element is waiting for a key, so escape closes the window
-- instead of cancelling the bind
local listeningKeybind = false

-- tracks whichever dropdown is open so a click anywhere else can close it
local activeDropdown = nil

-- set by the Servers tab so Unload can kill a pending search debounce
local cancelServerSearch = nil

-- drag windows around by the top bar
local function drag(topbar, window, canDrag)
    local token = {}
    local dragging, dragInput, dragStart, startPos

    track(topbar.InputBegan:Connect(function(input)
        if canDrag and not canDrag() then return end
        if activeDrag and activeDrag ~= token then return end
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            activeDrag = token
            dragging = true
            dragStart = input.Position
            startPos = window.Position
        end
    end))
    
    track(UserInputService.InputEnded:Connect(function(input)
        if activeDrag ~= token then return end
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            activeDrag = nil
            dragging = false
        end
    end))
    
    track(topbar.InputChanged:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
            dragInput = input
        end
    end))
    
    track(UserInputService.InputChanged:Connect(function(input)
        if input == dragInput and dragging then
            local delta = input.Position - dragStart
            window.Position = UDim2.new(startPos.X.Scale, startPos.X.Offset + delta.X, startPos.Y.Scale, startPos.Y.Offset + delta.Y)
        end
    end))
end

-- notifs
-- events are violet so they dont get mistaken for a normal accent toast
local NOTIF_COLORS = {
    normal = nil, -- falls through to the theme accent
    info = Color3.fromRGB(90, 180, 255),
    event = Color3.fromRGB(190, 125, 255),
    warning = Color3.fromRGB(255, 185, 65),
    error = Color3.fromRGB(255, 95, 95),
    success = Color3.fromRGB(80, 215, 130)
}

local NOTIF_ICONS = {
    normal = "info",
    info = "info",
    event = "sparkles",
    warning = "warning",
    error = "error",
    success = "success"
}

local notifs = {
    Enabled = true,
    Gui = nil,
    Container = nil,
    WideContainer = nil,
    Active = {},
    Queue = {},
    busy = false,
    Gen = 0
}

function notifs:Init(parent)
    if self.Gui and self.Gui.Parent and self.Container and self.Container.Parent then
        return -- already got one, reuse it
    end
    self.Gui = mk("ScreenGui", {
        Name = "RUI_Notifs",
        Parent = parent,
        DisplayOrder = RUI_ORDER_BASE + 5000,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    })
    ProtectGui(self.Gui)
    
    self.Container = mk("Frame", {
        Name = "Container",
        Parent = self.Gui,
        BackgroundTransparency = 1,
        Position = UDim2.new(1, -20, 1, -20),
        Size = UDim2.new(0, 300, 1, -40),
        AnchorPoint = Vector2.new(1, 1)
    })
    
    mk("UIListLayout", {
        Parent = self.Container,
        SortOrder = Enum.SortOrder.LayoutOrder,
        VerticalAlignment = Enum.VerticalAlignment.Bottom,
        Padding = UDim.new(0, 10)
    })

    -- separate lane for long notifications, same anchor so they stack cleanly
    self.WideContainer = mk("Frame", {
        Name = "WideContainer",
        Parent = self.Gui,
        BackgroundTransparency = 1,
        Position = UDim2.new(1, -20, 1, -20),
        Size = UDim2.new(0, 440, 1, -40),
        AnchorPoint = Vector2.new(1, 1)
    })
    mk("UIListLayout", {
        Parent = self.WideContainer,
        SortOrder = Enum.SortOrder.LayoutOrder,
        VerticalAlignment = Enum.VerticalAlignment.Bottom,
        Padding = UDim.new(0, 10)
    })
end

function notifs:dismiss(notifData)
    local notif = notifData.Frame
    if not notif or not notif.Parent then
        for i, d in ipairs(self.Active) do
            if d == notifData then table.remove(self.Active, i) break end
        end
        return
    end
    
    if notifData.dead then return end
    notifData.dead = true
    
    for i, d in ipairs(self.Active) do
        if d == notifData then table.remove(self.Active, i) break end
    end
    
    tween(notifData.TitleLbl, {TextTransparency = 1}, 0.2)
    tween(notifData.DescLbl, {TextTransparency = 1}, 0.2)
    tween(notifData.BarBg, {BackgroundTransparency = 1}, 0.2)
    tween(notifData.Bar, {BackgroundTransparency = 1}, 0.2)
    if notifData.AccentBar:IsA("ImageLabel") then
        tween(notifData.AccentBar, {ImageTransparency = 1}, 0.2)
    else
        tween(notifData.AccentBar, {BackgroundTransparency = 1}, 0.2)
    end
    tween(notifData.CloseBtn, {TextTransparency = 1, BackgroundTransparency = 1}, 0.2)
    tween(notif, {BackgroundTransparency = 1}, 0.2)
    local stroke = notif:FindFirstChildOfClass("UIStroke")
    if stroke then tween(stroke, {Transparency = 1}, 0.2) end
    
    task.wait(0.2)
    
    if notif and notif.Parent then
        tween(notif, {Position = UDim2.new(1, 50, notif.Position.Y.Scale, notif.Position.Y.Offset)}, 0.2)
        task.wait(0.2)
        if notif and notif.Parent then
            notif:Destroy()
        end
    end
end

-- accepts either (title, desc, duration, kind, long, icon) or a table:
-- {Title, Content, Duration, Type, Long, Icon}
function notifs:Notify(title, desc, duration, kind, long, icon)
    if not self.Enabled then return end
    local myGen = self.Gen

    if type(title) == "table" then
        local o = title
        title = o.Title or o.title or "Notification"
        desc = o.Content or o.content or o.Desc or o.desc
        duration = o.Duration or o.duration
        kind = o.Type or o.type or o.Kind or o.kind
        long = o.Long or o.long
        icon = o.Icon or o.icon
    end

    duration = duration or 5

    if self.busy then
        table.insert(self.Queue, {title, desc, duration, kind, long, icon})
        return
    end

    self.busy = true

    local function pump()
        if myGen ~= self.Gen then return end
        self.busy = false
        if #self.Queue > 0 then
            local q = table.remove(self.Queue, 1)
            self:Notify(q[1], q[2], q[3], q[4], q[5], q[6])
        end
    end

    if #self.Active >= 3 then
        local oldest = self.Active[1]
        task.spawn(function()
            pcall(function() self:dismiss(oldest) end)
            task.wait(0.2)
            if myGen ~= self.Gen then return end
            local ok, err = pcall(function() self:showNotif(title, desc, duration, kind, long, icon) end)
            if not ok then warn("notif broke: " .. tostring(err)) end
            pump()
        end)
    else
        task.spawn(function()
            if myGen ~= self.Gen then return end
            local ok, err = pcall(function() self:showNotif(title, desc, duration, kind, long, icon) end)
            if not ok then warn("notif broke: " .. tostring(err)) end
            pump()
        end)
    end
end

function notifs:showNotif(title, desc, duration, kind, long, icon)
    -- an in-flight toast can land after Unload tore the containers down
    if not self.Gui or not self.Container then return end
    local vp = (Workspace.CurrentCamera and Workspace.CurrentCamera.ViewportSize) or Vector2.new(1920, 1080)
    local notifWidth = math.min(long and 440 or 300, vp.X - 40)
    local parent = long and (self.WideContainer or self.Container) or self.Container
    if long and self.WideContainer then
        self.WideContainer.Size = UDim2.new(0, notifWidth, 1, -40)
    end
    -- measure against the real rendered label widths, not a guessed constant
    local titleWidth = notifWidth - 68
    local descWidth = notifWidth - 50

    local accent = Theme.Themes.Default.Accent
    if kind then
        local picked = NOTIF_COLORS[tostring(kind):lower()]
        if picked then accent = picked end
    end

    local notif = mk("Frame", {
        Parent = parent,
        Size = UDim2.new(1, 0, 0, 0),
        BackgroundTransparency = 1,
        ClipsDescendants = true,
        Position = UDim2.new(1, 50, 0, 0),
        Active = true
    })
    Theme:Register(notif, "BackgroundColor3", "Notification")
    mk("UICorner", { Parent = notif, CornerRadius = UDim.new(0, 12) })
    local stroke = mk("UIStroke", { Parent = notif, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.5 })
    Theme:Register(stroke, "Color", "Border")
    
    addShadow(notif, 0.4, 15)
    
    local iconName = icon or NOTIF_ICONS[tostring(kind or "normal"):lower()] or "info"
    local dot = mkIcon(iconName, notif, 16, nil, {
        Position = UDim2.new(0, 10, 0, 11),
        ImageColor3 = accent,
        ImageTransparency = 1
    }) or mk("Frame", {
        Parent = notif,
        Position = UDim2.new(0, 12, 0, 15),
        Size = UDim2.new(0, 8, 0, 8),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        BackgroundColor3 = accent
    })
    
    -- measure against the container width BEFORE building the labels, otherwise
    -- TextWrapped never gets a tall enough box and long text stays on one line
    local safeTitle = tostring(title or "Notification")
    local safeDesc = tostring(desc or "")
    local titleBounds = TextService:GetTextSize(safeTitle, 14, Enum.Font.GothamBold, Vector2.new(titleWidth, math.huge))
    local titleHeight = math.max(18, titleBounds.Y + 2)
    local descBounds = TextService:GetTextSize(safeDesc, 12, Enum.Font.GothamMedium, Vector2.new(descWidth, math.huge))
    -- cap the stack so a huge paste cant grow a notification off the screen
    local MAX_DESC_H = long and 132 or 64
    local descHeight = math.min(MAX_DESC_H, math.max(14, descBounds.Y + 4))

    local titleLbl = mk("TextLabel", {
        Parent = notif,
        BackgroundTransparency = 1,
        Position = UDim2.new(0, 34, 0, 10),
        Size = UDim2.new(1, -68, 0, titleHeight),
        Font = Enum.Font.GothamBold,
        Text = safeTitle,
        TextSize = 14,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextWrapped = true,
        TextTransparency = 1
    })
    Theme:Register(titleLbl, "TextColor3", "Text")

    local descLbl = mk("TextLabel", {
        Parent = notif,
        BackgroundTransparency = 1,
        Position = UDim2.new(0, 34, 0, titleHeight + 22),
        Size = UDim2.new(1, -50, 0, descHeight),
        Font = Enum.Font.GothamMedium,
        Text = safeDesc,
        TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextWrapped = true,
        TextTruncate = Enum.TextTruncate.AtEnd,
        TextTransparency = 1
    })
    Theme:Register(descLbl, "TextColor3", "SubText")
    
    local closeBtn = mk("TextButton", {
        Parent = notif,
        Position = UDim2.new(1, -26, 0, 8),
        Size = UDim2.new(0, 20, 0, 20),
        BackgroundTransparency = 1,
        Text = "x",
        Font = Enum.Font.GothamBold,
        TextSize = 14,
        TextTransparency = 1,
        AutoButtonColor = false
    })
    Theme:Register(closeBtn, "TextColor3", "SubText")
    
    local totalHeight = titleHeight + 22 + descHeight + 16
    
    local barBg = mk("Frame", {
        Parent = notif,
        BorderSizePixel = 0,
        Position = UDim2.new(0, 12, 1, -8),
        Size = UDim2.new(1, -24, 0, 3),
        BackgroundTransparency = 1
    })
    Theme:Register(barBg, "BackgroundColor3", "Border")
    mk("UICorner", {Parent = barBg, CornerRadius = UDim.new(1, 0)})
    
    local bar = mk("Frame", {
        Parent = barBg,
        BorderSizePixel = 0,
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1
    })
    bar.BackgroundColor3 = accent
    mk("UICorner", {Parent = bar, CornerRadius = UDim.new(1, 0)})
    
    local notifData = {
        Frame = notif,
        TitleLbl = titleLbl,
        DescLbl = descLbl,
        BarBg = barBg,
        Bar = bar,
        AccentBar = dot,
        CloseBtn = closeBtn,
        dead = false
    }
    table.insert(self.Active, notifData)
    
    track(closeBtn.MouseEnter:Connect(function()
        if notifData.dead then return end
        closeBtn.TextColor3 = Theme.Themes.Default.Text
    end))
    track(closeBtn.MouseLeave:Connect(function()
        if notifData.dead then return end
        closeBtn.TextColor3 = Theme.Themes.Default.SubText
    end))
    track(closeBtn.MouseButton1Down:Connect(function()
        if notifData.dead then return end
        -- Click is a bg color, way too dark to read as text
        closeBtn.TextColor3 = accent
    end))
    track(closeBtn.MouseButton1Up:Connect(function()
        if notifData.dead then return end
        closeBtn.TextColor3 = Theme.Themes.Default.Text
    end))
    track(closeBtn.MouseButton1Click:Connect(function()
        if touchDragged() then return end
        if notifData.dead then return end
        self:dismiss(notifData)
    end))
    
    -- clean slide + fade in, no Back overshoot
    tween(notif, {
        Size = UDim2.new(1, 0, 0, totalHeight),
        Position = UDim2.new(0, 0, 0, 0),
        BackgroundTransparency = 0
    }, 0.3, Enum.EasingStyle.Sine)
    tween(titleLbl, {TextTransparency = 0}, 0.26, Enum.EasingStyle.Sine)
    tween(descLbl, {TextTransparency = 0}, 0.26, Enum.EasingStyle.Sine)
    tween(barBg, {BackgroundTransparency = 0.5}, 0.26, Enum.EasingStyle.Sine)
    tween(bar, {BackgroundTransparency = 0}, 0.26, Enum.EasingStyle.Sine)
    if dot:IsA("ImageLabel") then
        tween(dot, {ImageTransparency = 0}, 0.26, Enum.EasingStyle.Sine)
    else
        tween(dot, {BackgroundTransparency = 0}, 0.26, Enum.EasingStyle.Sine)
    end
    tween(closeBtn, {TextTransparency = 0}, 0.26, Enum.EasingStyle.Sine)
    tween(stroke, {Transparency = 0.5}, 0.26, Enum.EasingStyle.Sine)
    
    task.spawn(function()
        local t = tween(bar, {Size = UDim2.new(0, 0, 1, 0)}, duration, Enum.EasingStyle.Linear)
        t.Completed:Wait()
        
        if notifData.dead then return end
        self:dismiss(notifData)
    end)
end

-- saved flags for reset button n stuff
-- flagDefs and flagValues get filled the second someone calls CreateToggle and not
-- when the tab actually builds, otherwise reset + configs do nothing if they never
-- opened that tab. savedFlags holds the Set() closures once the element exists.
local savedFlags = {}
local flagDefs = {}
local flagValues = {}
local flagCount = 0

local function nextFlag()
    flagCount = flagCount + 1
    return "__flag_" .. flagCount
end

local function registerFlag(name, default, kind)
    if not name then return end
    if not flagDefs[name] then
        flagDefs[name] = {Default = default, Kind = kind}
    end
    if flagValues[name] == nil then
        flagValues[name] = default
    end
end

-- saved key for the gate, tied to the hwid so a key pasted onto another
-- machine dont just quietly work
local KEY_FOLDER = "RUI"
local keyFileName = KEY_FOLDER .. "/key.txt"

local function getHwid()
    if gethwid then
        local ok, id = pcall(gethwid)
        if ok and id then
            return tostring(id)
        end
    end
    return "nohwid"
end

local function readKey()
    if not isfile or not readfile then return nil end
    local ok, raw = pcall(function()
        if not isfile(keyFileName) then return nil end
        return readfile(keyFileName)
    end)
    if not ok or not raw then return nil end
    local key, hwid = tostring(raw):match("^(.-)|(.*)$")
    if not key or key == "" or hwid ~= getHwid() then return nil end
    return key
end

local function writeKey(key)
    if not writefile then return end
    pcall(function()
        if isfolder and not isfolder(KEY_FOLDER) then makefolder(KEY_FOLDER) end
        writefile(keyFileName, key .. "|" .. getHwid())
    end)
end

local function clearKey()
    local del = delfile or deletefile
    if not del or not isfile then return end
    pcall(function()
        if isfile(keyFileName) then del(keyFileName) end
    end)
end

-- ============ configs ============
-- handles returned by Create* live here so they stay in sync with the element
-- once it eventually builds
local handleByFlag = {}

local flagSyncing = {}
-- flags that came off a config load while their element did not exist yet. the
-- first build of that element fires the callback once so the feature is on, not
-- just drawn as on
local flagPending = {}
-- consumer callbacks by flag, captured at Create* time so a config load can
-- activate unbuilt tabs immediately instead of waiting for their first open
local flagCallbacks = {}
local function registerFlagCallback(name, callback)
    if name and type(callback) == "function" then
        flagCallbacks[name] = callback
    end
end

local function registerFlagObject(name, obj)
    if not name then return end
    local list = savedFlags[name]
    if not list then
        list = {}
        savedFlags[name] = list
    end
    table.insert(list, obj)
    -- a newly built element starts at the current value without firing anyone
    if flagValues[name] ~= nil then
        pcall(function() obj:Set(flagValues[name], true) end)
    end
    -- ...unless that value came off a loaded config while this tab was unbuilt.
    -- one callback, guarded so the store inside Set does not re-enter
    if flagPending[name] then
        flagPending[name] = nil
        flagSyncing[name] = true
        pcall(function() obj:Set(flagValues[name], false) end)
        flagSyncing[name] = nil
    end
end

local function applyFlagObjects(name, val, fireCallback)
    if flagSyncing[name] then return end
    flagSyncing[name] = true
    local list = savedFlags[name]
    if list then
        for i, obj in ipairs(list) do
            if type(obj.Set) == "function" then
                local silent = not (fireCallback and i == 1)
                pcall(function() obj:Set(val, silent) end)
            end
        end
    end
    flagSyncing[name] = nil
end

local function storeFlag(name, val, silent)
    if not name then return end
    flagValues[name] = val
    local hs = handleByFlag[name]
    if hs then
        for _, h in ipairs(hs) do
            h.Value = val
        end
    end
    if silent then return end
    applyFlagObjects(name, val, false)
end

local function setFlagValue(name, val)
    if savedFlags[name] then
        applyFlagObjects(name, val, true)
    else
        -- element has not built yet, store the value so flagStart picks it up
        storeFlag(name, val)
    end
end

-- elements build lazy so they have to start from whatever the loaded config says,
-- otherwise opening a tab for the first time after a load stomps the saved value
local function flagStart(compDef, fallback)
    if compDef.Flag then
        local v = flagValues[compDef.Flag]
        if v ~= nil then return v end
    end
    return fallback
end

-- saved ui setups, one folder per script that loads the lib:
--     RUI/<scope>/Configs/<name>.cfg
-- scope comes from CreateWindow{ConfigScope = ...}, then getgenv().RUI_CONFIG_SCOPE,
-- then the name of the script that called in. the window Title is never used:
-- it is display text and several scripts can carry the same one. with nothing
-- detectable it falls back to the flat RUI/Configs so a console exec still
-- finds its files
local CONFIG_ROOT = "RUI"
local configScope = nil
local CONFIG_FOLDER = CONFIG_ROOT .. "/Configs"
local CONFIG_INDEX = CONFIG_FOLDER .. "/index.json"

local function cleanCfgName(name)
    name = tostring(name or ""):gsub("[^%w%-_]", "")
    if #name == 0 then return nil end
    if #name > 40 then name = name:sub(1, 40) end
    return name
end

-- one path segment, spaces become dashes so a script name is still readable
local function cleanScopeName(name)
    if type(name) ~= "string" then return nil end
    local s = name:gsub("[^%w%-_ ]", ""):gsub("%s+", "-")
    if #s == 0 then return nil end
    if #s > 32 then s = s:sub(1, 32) end
    return s
end

-- makefolder does not always build parents, so walk the path
local function ensureTree(path)
    if not isfolder or not makefolder then return end
    local built = nil
    for part in tostring(path):gmatch("[^/]+") do
        built = built and (built .. "/" .. part) or part
        if not isfolder(built) then makefolder(built) end
    end
end

local function ensureFolder()
    if not isfolder or not makefolder then return end
    ensureTree(KEY_FOLDER)
    ensureTree(CONFIG_FOLDER)
end

-- every config helper takes the folder it works on. nil means the library
-- default (CONFIG_FOLDER), a path means that window's own folder, so one
-- library instance can serve several scripts without them seeing each other
local function cfgPath(name, folder)
    return (folder or CONFIG_FOLDER) .. "/" .. name .. ".cfg"
end

-- nil scope keeps the flat RUI/Configs layout. returns the folder now in use
local function applyConfigScope(name)
    local clean = cleanScopeName(name)
    configScope = clean
    if clean then
        CONFIG_FOLDER = CONFIG_ROOT .. "/" .. clean .. "/Configs"
    else
        CONFIG_FOLDER = CONFIG_ROOT .. "/Configs"
    end
    CONFIG_INDEX = CONFIG_FOLDER .. "/index.json"
    ensureFolder()
    return CONFIG_FOLDER
end

-- who is asking. name alone is not enough: several scripts can all be called
-- "FinWare", so the full name goes in the id and the plain name stays the
-- folder guess
local function scriptIdentity()
    if type(getcallingscript) ~= "function" then return nil, nil end
    local ok, script = pcall(getcallingscript)
    if not ok or not script then return nil, nil end
    local ok1, nm = pcall(function() return script.Name end)
    if not ok1 or type(nm) ~= "string" or nm == "" then return nil, nil end
    local id = nm
    local ok2, full = pcall(function() return script:GetFullName() end)
    if ok2 and type(full) == "string" and full ~= "" then id = nm .. "|" .. full end
    return id, nm
end

local function dirOf(path)
    return tostring(path):match("^(.*)/[^/]+$")
end

local function writeJson(path, data)
    if not writefile then return false end
    local ok = pcall(function()
        ensureTree(dirOf(path) or CONFIG_FOLDER)
        writefile(path, HttpService:JSONEncode(data))
    end)
    return ok
end

local function readJson(path)
    if not isfile or not readfile then return nil end
    local ok, raw = pcall(function()
        if not isfile(path) then return nil end
        return readfile(path)
    end)
    if not ok or not raw then return nil end
    local ok2, data = pcall(function()
        return HttpService:JSONDecode(raw)
    end)
    if not ok2 or type(data) ~= "table" then return nil end
    return data
end

local function ownerFile(folder)
    return folder .. "/owner.json"
end

-- two scripts that resolve to the same folder name must not eat each others
-- saves. the first one to open the folder writes its id there, a different id
-- moves to <name>-2, -3 and so on. no id at all means the executor cannot say
-- who is calling, so the plain name is used and the scripts share
local function claimScope(name, identity)
    if not identity then return name end
    for i = 1, 12 do
        local candidate = i == 1 and name or (name .. "-" .. i)
        local folder = CONFIG_ROOT .. "/" .. candidate .. "/Configs"
        local owner = readJson(ownerFile(folder))
        local held = type(owner) == "table" and type(owner.Id) == "string" and owner.Id or nil
        if held == nil or held == identity then
            writeJson(ownerFile(folder), {Id = identity})
            return candidate
        end
    end
    return nil
end

-- set when a scope was chosen on purpose (ConfigScope option, SetConfigScope,
-- RUI_CONFIG_SCOPE). auto detection only runs while this is false, so a
-- second window never moves the folder out from under the first
local configScopeLocked = false

-- the chunk this library was compiled into. used to skip our own frames while
-- looking for the script that called in
local LIB_SOURCE = nil
do
    local ok, src = pcall(function() return debug.info(1, "s") end)
    if ok and type(src) == "string" then LIB_SOURCE = src end
end

-- executors that do not fill getcallingscript still name the chunk a script
-- was compiled from: "=name.lua", "@C:/path/name.lua" or a loadstring blob.
-- take the basename, drop the extension. a [string ...] blob has no stable
-- name and is refused rather than guessed at
local function scopeFromSource(src)
    if type(src) ~= "string" or src == "" or src == LIB_SOURCE then return nil end
    local head = src:sub(1, 1)
    if head == "[" or head == "(" then return nil end
    if head == "=" or head == "@" then src = src:sub(2) end
    src = src:match("([^/\\]+)$") or src
    src = src:gsub("%.[%w]+$", "")
    if src == "" then return nil end
    return cleanScopeName(src)
end

-- walk the stack outward from here and take the first frame that is not this
-- library. returns the short name and the raw source for the identity
local function chunkScope()
    if type(debug) ~= "table" or type(debug.info) ~= "function" then return nil, nil end
    for level = 2, 12 do
        local ok, src = pcall(function() return debug.info(level, "s") end)
        if ok and type(src) == "string" and src ~= "" then
            local name = scopeFromSource(src)
            if name then return name, src end
        end
    end
    return nil, nil
end

-- one line, one time per session. if the executor hides everything there is
-- nothing to derive a folder from, and the scripts would silently share
local warnedScope = false
local function warnNoScope()
    if warnedScope or not print then return end
    warnedScope = true
    pcall(function()
        print("[RUI] no calling script name available, configs go to " .. CONFIG_FOLDER
            .. ". pass CreateWindow{ConfigScope=\"...\"} or set getgenv().RUI_CONFIG_SCOPE to split scripts.")
    end)
end

-- the config names also live in an index file next to them. some executors
-- ship no directory listing at all, and without this the saved list is empty
-- even though the files are on disk
local function readConfigIndex(folder)
    local data = readJson((folder or CONFIG_FOLDER) .. "/index.json")
    local out = {}
    if type(data) ~= "table" then return out end
    for _, name in ipairs(data) do
        if type(name) == "string" and name ~= "" then
            table.insert(out, name)
        end
    end
    return out
end

local function writeConfigIndex(names, folder)
    local out, seen = {}, {}
    for _, name in ipairs(names) do
        if type(name) == "string" and name ~= "" and not seen[name] then
            seen[name] = true
            table.insert(out, name)
        end
    end
    table.sort(out)
    writeJson((folder or CONFIG_FOLDER) .. "/index.json", out)
end

-- an index entry is only believed while the file is actually there, so a
-- config deleted by hand stops showing up on the next scan
local function configExists(name, folder)
    if type(isfile) ~= "function" then return true end
    local ok, got = pcall(isfile, cfgPath(name, folder))
    return ok and got == true
end

-- one name per folder that gets applied by itself at CreateWindow, so a script
-- can ship with its setup already on. stays inside the folder, so script 2
-- never inherits script 1's auto pick
local function autoFile(folder)
    return (folder or CONFIG_FOLDER) .. "/auto.json"
end

local function readAutoName(folder)
    local data = readJson(autoFile(folder))
    if type(data) == "table" and type(data.Name) == "string" and data.Name ~= "" then
        return data.Name
    end
    return nil
end

-- customize state: theme preset and UI opacity survive a re-execute. one small
-- file in the folder the fab position already uses, same guards, so an executor
-- without writefile simply keeps the in-memory value for the session
local UI_STATE_FILE = "RUI/ui.cfg"
local UI_OPACITY_MIN, UI_OPACITY_MAX = 0, 0.8
local savedUi = readJson(UI_STATE_FILE)
if type(savedUi) ~= "table" then savedUi = {} end

local function clampOpacity(v)
    v = tonumber(v)
    if not v or v ~= v then return 0.02 end
    return math.clamp(v, UI_OPACITY_MIN, UI_OPACITY_MAX)
end

local function saveUiState()
    writeJson(UI_STATE_FILE, {
        Theme = Theme.CurrentTheme,
        Opacity = clampOpacity(savedUi.Opacity),
        Sidebar = savedUi.Sidebar and true or false,
        Island = savedUi.Island ~= false
    })
end

-- a slider drag fires dozens of callbacks, the file only needs the last one
local uiSaveQueued = false
local function queueUiStateSave()
    if uiSaveQueued then return end
    uiSaveQueued = true
    task.delay(0.5, function()
        uiSaveQueued = false
        saveUiState()
    end)
end

-- applied before the first window exists so every registered colour picks it up
-- old ui.cfg files saved "Midnight"; that preset is now "FinWare"
if type(savedUi.Theme) == "string" and savedUi.Theme == "Midnight" then
    savedUi.Theme = "FinWare"
end
if type(savedUi.Theme) == "string" and Theme.Themes[savedUi.Theme] then
    pcall(function() Theme:SetTheme(savedUi.Theme) end)
end
savedUi.Opacity = clampOpacity(savedUi.Opacity)

-- main lib
-- teleport survival. queue_on_teleport runs a string in the next server.
-- the old build gated this on a small stale place list, so newer games never
-- armed. this build treats a live FinWare loader session as universal, keeps a
-- generated boot file that re-arms itself through fast hops, and re-arms from
-- RUI teleport buttons plus LocalPlayer.OnTeleport.
-- the toggle is its own preference (RUI/queue.cfg), outside the config system.
local QUEUE_FILE = "RUI/queue.cfg"
local QUEUE_BOOT_FILE = "RUI/teleport-boot.lua"
local QUEUE_AEGIS_URL = "https://api.aegisloader.com/loader/QhEnmpFVE9"
local queueTpOn = true
do
    local ok, raw = pcall(function()
        if isfile and readfile and isfile(QUEUE_FILE) then return readfile(QUEUE_FILE) end
    end)
    if ok and type(raw) == "string" and raw:gsub("%s", "") == "0" then
        queueTpOn = false
    end
end
local function writeQueuePref()
    if not writefile then return end
    pcall(function()
        if isfolder and not isfolder("RUI") then makefolder("RUI") end
        writefile(QUEUE_FILE, queueTpOn and "1" or "0")
    end)
end

-- fallback gate for a manually executed RUI copy with no loader globals.
-- loader-launched FinWare sessions do not depend on this list staying current.
local QUEUE_PLACES = {
    [130878180532794] = true, -- RoChess
    [99793886804887] = true, -- Minesweeper Duels
    [89083628291452] = true, -- Chess Duels
    [99228700827400] = true, -- Chess Battle
    [80635699394381] = true, -- BloxChess
    [125517737144798] = true, -- WordConnect
    [108355946845857] = true, -- Find The Anomaly
    [104950695908342] = true, -- Find The Anomaly lobby
    [100215606043861] = true, -- Find The Anomaly lobby (alt)
    [79041347180731] = true, -- Checkmate
    [73274756083320] = true, -- Stay-Alive
    [86705457545926] = true, -- Chess
    [102109493161335] = true, -- Chess League
    [139394516128799] = true, -- Chess Club
    [73228667647696] = true, -- Think Fast! Word Duel
    [122378709558996] = true, -- Spin and Hide
    [98679972404202] = true, -- Not a Passenger
    [106834664309279] = true, -- Not a Passenger lobby
    [80334177393114] = true, -- Burn Every Pixel
    [110350077482444] = true, -- VERSUS
    [88130366883073] = true, -- VERSUS beginner servers
    [107432910600267] = true, -- Deceive
    [80150624040985] = true, -- Remnant
    [112270456220062] = true, -- Blind but Dangerous
    [94217045453265] = true, -- Dueling Grounds
    [127962920034579] = true, -- The Bleak
    [78884249003161] = true, -- Voxel Wars
    [135410206508285] = true, -- The Last Train [Anomaly] lobby
    [106183111923835] = true, -- The Last Train [Anomaly] run
    [96726234096931] = true, -- Paintball League
    [98440368952605] = true, -- Phonk Chess
    [7871169780] = true, -- bLockerman's Minesweeper
    [93365009198479] = true, -- Play Chess!
    [116921506811323] = true, -- 8 Ball Duels
}

local teleportState = {
    armed = false,
    lastReason = "init",
    lastOk = false,
    lastMode = "",
    lastError = "",
}

local function teleportGen()
    return (type(getgenv) == "function" and getgenv()) or _G
end

local function resolveTeleportQueueFn()
    if type(queue_on_teleport) == "function" then return queue_on_teleport end
    if type(queueonteleport) == "function" then return queueonteleport end
    if type(queue_on_tp) == "function" then return queue_on_tp end
    if type(queueontp) == "function" then return queueontp end
    if type(syn) == "table" and type(syn.queue_on_teleport) == "function" then
        return syn.queue_on_teleport
    end
    return nil
end

-- the loader and key system publish these before the game payload and RUI run.
-- that marker is the universal lane: every current and future FinWare game
-- launched through the loader arms without another place-list update.
local function finwareTeleportSession()
    local g = teleportGen()
    if type(g) ~= "table" then return false end
    local cfg = g.FINWARE_TELEPORT_QUEUE
    if cfg == false then return false end
    if type(cfg) == "table" and cfg.Enabled == false then return false end
    if cfg == true or type(cfg) == "table" then return true end
    return g.FINWARE_LOAD_TOKEN ~= nil
        or g.FINWARE_LOADER_LAST ~= nil
        or g.FINWARE_AUTHED == true
end

local function teleportQueueAllowed(targetPlaceId)
    if not queueTpOn then return false end
    if finwareTeleportSession() then return true end
    local placeId = tonumber(targetPlaceId) or game.PlaceId
    return QUEUE_PLACES[placeId] == true
end

local function queueReload(code)
    if not queueTpOn then return false end
    if type(code) ~= "string" or code == "" then return false end
    local q = resolveTeleportQueueFn()
    if type(q) ~= "function" then return false end
    local ok = pcall(q, code)
    return ok == true
end

-- this runs in the next server before RUI exists. keep it dependency-free.
local TELEPORT_BOOT_TEMPLATE = [==[
-- RUI teleport boot. generated by rui.lua, do not edit by hand.
local __fwJob = tostring(game.PlaceId) .. ":" .. tostring(game.JobId)
local __fwG = (type(getgenv) == "function" and getgenv()) or _G
if __fwG.__RUI_TP_BOOT_JOB == __fwJob then return end
__fwG.__RUI_TP_BOOT_JOB = __fwJob

local function __fwQueueOff()
    if type(readfile) ~= "function" or type(isfile) ~= "function" or not isfile("RUI/queue.cfg") then
        return false
    end
    local ok, data = pcall(readfile, "RUI/queue.cfg")
    return ok and type(data) == "string" and data:gsub("%s", "") == "0"
end
if __fwQueueOff() then return end

local function __fwQueueFn()
    if type(queue_on_teleport) == "function" then return queue_on_teleport end
    if type(queueonteleport) == "function" then return queueonteleport end
    if type(queue_on_tp) == "function" then return queue_on_tp end
    if type(queueontp) == "function" then return queueontp end
    if type(syn) == "table" and type(syn.queue_on_teleport) == "function" then
        return syn.queue_on_teleport
    end
    return nil
end

-- re-arm before the network load. a fast second hop can happen before RUI
-- loads in this server; the boot itself is the persistent queue owner.
local __q = __fwQueueFn()
if type(__q) == "function" then
    local __queued = pcall(__q, 'loadstring(readfile("RUI/teleport-boot.lua"))()')
    if __queued then
        __fwG.__RUI_TP_BOOT_QUEUED_KEY = __fwJob
    end
end

-- a new JobId means a new server. an old loader duplicate record must not
-- suppress the loader that is about to run here.
local __last = __fwG.FINWARE_LOADER_LAST
if type(__last) == "table" then
    local __samePlace = __last.place == game.PlaceId
    local __sameJob = __last.job ~= nil and __last.job == game.JobId
    if not (__samePlace and __sameJob) then
        __fwG.FINWARE_LOADER_LAST = nil
    end
end

local __okGet, __src = pcall(function()
    return game:HttpGet("__FW_AEGIS_URL__")
end)
if __okGet and type(__src) == "string" and #__src > 100 then
    local __okLoad, __chunk = pcall(loadstring, __src)
    if __okLoad and type(__chunk) == "function" then
        pcall(__chunk)
    end
end
]==]

local TELEPORT_READER = [==[
local __ok, __src = pcall(readfile, "RUI/teleport-boot.lua")
if __ok and type(__src) == "string" and #__src > 50 then
    local __okFn, __chunk = pcall(loadstring, __src)
    if __okFn and type(__chunk) == "function" then
        pcall(__chunk)
    end
end
]==]

local function buildTeleportBootSource()
    local src = TELEPORT_BOOT_TEMPLATE:gsub("__FW_AEGIS_URL__", function()
        return QUEUE_AEGIS_URL
    end)
    local g = teleportGen()
    local extra = type(g) == "table" and g.RUI_TELEPORT_CODE or nil
    if type(extra) == "string" and extra ~= "" then
        src = src .. "\n-- consumer teleport code\n" .. extra .. "\n"
    end
    return src
end

local function writeTeleportBootFile()
    if type(writefile) ~= "function" then return false end
    local src = buildTeleportBootSource()
    local ok = pcall(function()
        if type(makefolder) == "function" and type(isfolder) == "function" and not isfolder("RUI") then
            makefolder("RUI")
        end
        writefile(QUEUE_BOOT_FILE, src)
    end)
    return ok == true
end

local function simpleTeleportLoaderCode()
    local code = 'loadstring(game:HttpGet("' .. QUEUE_AEGIS_URL .. '"))()'
    local g = teleportGen()
    local extra = type(g) == "table" and g.RUI_TELEPORT_CODE or nil
    if type(extra) == "string" and extra ~= "" then
        code = code .. "\n" .. extra
    end
    return code
end

local function armTeleportBoot(reason, targetPlaceId, force)
    teleportState.lastReason = tostring(reason or "unknown")
    teleportState.lastError = ""
    if not queueTpOn then
        teleportState.lastError = "off"
        return false, "off"
    end
    -- one live queue per Lua state. teleport destroys this state and the boot
    -- owns the next one; repeated OnTeleport states must not stack readers.
    if not force and teleportState.armed then
        return true, "already-armed"
    end
    if not teleportQueueAllowed(targetPlaceId) then
        teleportState.lastError = "unsupported-place"
        return false, "gate"
    end
    local q = resolveTeleportQueueFn()
    if type(q) ~= "function" then
        teleportState.lastError = "missing-queue-fn"
        return false, "no-queue"
    end

    local payload, mode
    if writeTeleportBootFile() then
        payload = TELEPORT_READER
        mode = "file"
    else
        -- executors without file persistence still get the old one-shot lane.
        payload = simpleTeleportLoaderCode()
        mode = "direct"
    end

    local ok, err = pcall(q, payload)
    teleportState.lastOk = ok == true
    teleportState.lastMode = mode
    if ok then
        teleportState.armed = true
        local g = teleportGen()
        if type(g) == "table" then
            g.__RUI_TP_ARMED_JOB = game.JobId
        end
    else
        teleportState.lastError = tostring(err)
    end
    return ok == true, mode
end

-- startup arm. loader globals are already present when RUI is fetched by a
-- FinWare game payload; the place table covers a manual RUI run. if the
-- teleport boot already re-armed this JobId, do not stack a second reader.
do
    local startupGen = teleportGen()
    local startupKey = tostring(game.PlaceId) .. ":" .. tostring(game.JobId)
    if type(startupGen) == "table" and startupGen.__RUI_TP_BOOT_QUEUED_KEY == startupKey then
        teleportState.armed = true
        teleportState.lastOk = true
        teleportState.lastMode = "boot"
        teleportState.lastReason = "boot-already-armed"
    else
        armTeleportBoot("startup")
    end
end

-- game-initiated teleports do not go through RUI buttons. arm on the earliest
-- teleport state the client exposes; the armed flag makes repeats cheap.
track(LocalPlayer.OnTeleport:Connect(function(state, placeId)
    local active = false
    for _, stateName in ipairs({ "RequestedFromServer", "Starting", "Started", "InProgress" }) do
        local ok, enumValue = pcall(function()
            return Enum.TeleportState[stateName]
        end)
        if ok and enumValue ~= nil and state == enumValue then
            active = true
            break
        end
    end
    if active then
        armTeleportBoot("on-teleport", placeId)
    end
end))

-- every RUI-owned teleport passes through this so the queue is fresh even if
-- the startup queue was consumed or an executor cleared it.
local function fwTeleport(method, ...)
    local targetPlaceId = ...
    armTeleportBoot("teleport:" .. tostring(method), targetPlaceId)
    return TeleportService[method](TeleportService, ...)
end

local Library = {
    Windows = {},
    Unloaded = false,
    ToggleKeybind = Enum.KeyCode.RightShift,
    -- key services, plug one in before CreateWindow and the gate just works
    Services = {},
    -- flip on if u want errors popping up instead of vanishing
    Debug = false,
    Gate = nil
}

-- queue a code string to run after the next teleport (see queueReload)
function Library:QueueOnTeleport(code)
    return queueReload(code)
end

function Library:ArmTeleportQueue(targetPlaceId)
    return armTeleportBoot("api", targetPlaceId, true)
end

function Library:GetTeleportQueueState()
    return {
        On = queueTpOn,
        Armed = teleportState.armed,
        LastReason = teleportState.lastReason,
        LastOk = teleportState.lastOk,
        LastMode = teleportState.lastMode,
        LastError = teleportState.lastError,
        QueueFunction = type(resolveTeleportQueueFn()) == "function",
        FinWareSession = finwareTeleportSession(),
        PlaceAllowed = teleportQueueAllowed(),
        PlaceId = game.PlaceId,
        BootFile = QUEUE_BOOT_FILE,
    }
end

function Library:SafeCallback(callback, ...)
    if not callback then return end
    local args = {...}
    task.spawn(function()
        local ok, err = pcall(function()
            callback(unpack(args))
        end)
        if not ok and Library.Debug then
            notifs:Notify("Error", tostring(err), 8)
        end
    end)
end

function Library:Notify(title, desc, duration, kind, long, icon)
    return notifs:Notify(title, desc, duration, kind, long, icon)
end

function Library:NotifyInfo(title, desc, duration, icon)
    return notifs:Notify(title, desc, duration, "info", false, icon)
end

function Library:NotifyEvent(title, desc, duration, icon)
    return notifs:Notify(title, desc, duration, "event", false, icon)
end

function Library:NotifyWarning(title, desc, duration, icon)
    return notifs:Notify(title, desc, duration, "warning", false, icon)
end

function Library:NotifyError(title, desc, duration, icon)
    return notifs:Notify(title, desc, duration, "error", false, icon)
end

function Library:NotifySuccess(title, desc, duration, icon)
    return notifs:Notify(title, desc, duration, "success", false, icon)
end

function Library:NotifyLong(title, desc, duration, kind, icon)
    return notifs:Notify(title, desc, duration, kind, true, icon)
end

-- ---- theme stuff, was only reachable from the customize tab before ----

function Library:SetTheme(name)
    if Theme:SetTheme(name) == false then
        return false
    end
    return self:GetCurrentTheme()
end

function Library:GetThemes()
    local names = {}
    for name in pairs(Theme.Themes) do
        if name ~= "Default" then
            table.insert(names, name)
        end
    end
    table.sort(names)
    return names
end

function Library:GetCurrentTheme()
    return Theme.CurrentTheme
end

-- lets people drop in their own presets without editing the table
function Library:AddTheme(name, colors)
    if type(name) ~= "string" or #name == 0 then return false end
    if name == "Default" then return false end -- would clobber the internal alias
    if type(colors) ~= "table" then return false end
    for key, val in pairs(colors) do
        if type(key) ~= "string" or typeof(val) ~= "Color3" then return false end
    end
    local full = {}
    local base = Theme.Themes[Theme.CurrentTheme] or Theme.Themes[DEFAULT_THEME]
    for key, val in pairs(base) do
        full[key] = val
    end
    for key, val in pairs(colors) do
        full[key] = val
    end
    Theme.Themes[name] = full
    return true
end

-- ---- key services ----

-- edge fades for any scrolling frame: top/bottom background gradient
-- masks that appear only when content is scrolled past that edge.
-- (Roblox cannot blur UI behind a frame; this is the standard stand-in)
function Library._AddEdgeFade(scroll)
    local host = scroll and scroll.Parent
    if not host then return end
    local fades = {}
    for _, spec in ipairs({{0, false}, {1, true}}) do
        local fade = mk("Frame", {
            Parent = host,
            Position = spec[1] == 0 and scroll.Position
                or scroll.Position + UDim2.new(0, 0, scroll.Size.Y.Scale, scroll.Size.Y.Offset) - UDim2.new(0, 0, 0, 26),
            Size = UDim2.new(scroll.Size.X.Scale, scroll.Size.X.Offset, 0, 26),
            BackgroundColor3 = Theme.Themes.Default.Background,
            BorderSizePixel = 0,
            ZIndex = 10,
            Visible = false
        })
        Theme:Register(fade, "BackgroundColor3", "Background")
        mk("UIGradient", {
            Parent = fade,
            Rotation = 90,
            Transparency = NumberSequence.new({
                NumberSequenceKeypoint.new(0, spec[2] and 1 or 0),
                NumberSequenceKeypoint.new(1, spec[2] and 0 or 1)
            })
        })
        fades[spec[1] == 0 and 1 or 2] = fade
    end
    local function refresh()
        local pos = scroll.CanvasPosition.Y
        fades[1].Visible = pos > 2
        fades[2].Visible = pos + scroll.AbsoluteSize.Y < scroll.AbsoluteCanvasSize.Y - 2
    end
    track(scroll:GetPropertyChangedSignal("CanvasPosition"):Connect(refresh))
    track(scroll:GetPropertyChangedSignal("AbsoluteCanvasSize"):Connect(refresh))
    track(scroll:GetPropertyChangedSignal("AbsoluteSize"):Connect(refresh))
    task.defer(refresh)
end

function Library:SetIcon(name, id)
    if type(name) ~= "string" then return false end
    ICONS[name] = id
    return true
end

function Library:AddIcons(tbl)
    if type(tbl) ~= "table" then return false end
    for name, id in pairs(tbl) do
        ICONS[name] = id
    end
    return true
end

function Library:GetIcon(name)
    return ICONS[name]
end

function Library:SetImage(name, id)
    if type(name) ~= "string" then return false end
    IMAGES[name] = id
    return true
end

function Library:AddImages(tbl)
    if type(tbl) ~= "table" then return false end
    for name, id in pairs(tbl) do
        IMAGES[name] = id
    end
    return true
end

function Library:GetImage(name)
    return imageId(name)
end

function Library:GetIcons()
    local names = {}
    for name in pairs(ICONS) do
        table.insert(names, name)
    end
    table.sort(names)
    return names
end

function Library:RegisterService(name, def)
    if type(name) ~= "string" or type(def) ~= "table" then return false end
    self.Services[name] = def
    return true
end

function Library:HasKey()
    local e = (getgenv and getgenv()) or _G
    return e.SCRIPT_KEY ~= nil
end

function Library:WaitForKey(timeout)
    local deadline = timeout and (os.clock() + timeout) or nil
    while not self:HasKey() do
        if self.Unloaded then
            return false
        end
        if deadline and os.clock() > deadline then
            return false
        end
        task.wait(0.1)
    end
    return true
end

function Library:Unload()
    if self.Unloaded then return end
    self.Unloaded = true
    -- a new window can be built after this, so clear every table that held
    -- state from the old one, not just the visible instances
    table.clear(notifs.Active)
    table.clear(notifs.Queue)
    notifs.busy = false
    notifs.Gen = notifs.Gen + 1
    notifs.Enabled = true
    if notifs.Gui then
        pcall(function() notifs.Gui:Destroy() end)
    end
    notifs.Gui = nil
    notifs.Container = nil
    notifs.WideContainer = nil
    modalGui = nil
    table.clear(flagDefs)
    flagCount = 0
    table.clear(handleByFlag)
    table.clear(staticIconColors)
    activeDrag = nil
    listeningKeybind = false
    gateOverlay, gateCard, gateStroke = nil, nil, nil
    self.GateCard = nil
    self.Gate = nil
    activeDropdown = nil
    if cancelServerSearch then cancelServerSearch() end
    cancelServerSearch = nil
    for _, c in pairs(cons) do
        pcall(function()
            if typeof(c) == "RBXScriptConnection" then
                c:Disconnect()
            elseif typeof(c) == "Instance" then
                c:Destroy()
            elseif type(c) == "function" then
                c()
            end
        end)
    end
    -- unload can happen while the gate is still up (its exit button), make
    -- sure the input block does not outlive the ui
    pcall(function()
        ContextActionService:UnbindAction(GATE_BLOCK_ACTION)
        ContextActionService:UnbindAction(GATE_BLOCK_KEYS)
    end)
    table.clear(cons)
    table.clear(Theme.themed)
    table.clear(savedFlags)
    table.clear(flagSyncing)
    table.clear(flagPending)
    table.clear(flagCallbacks)
    table.clear(flagValues)
    table.clear(toggleRefresh)
    table.clear(Library.Windows)
end

function Library:GetWindow()
    return self.Windows[1]
end

-- ============ configs ============
-- flags go in as plain values, a keybind gets stored by its name since json
-- has no idea what an Enum is

local function packFlags()
    local out = {}
    for name, def in pairs(flagDefs) do
        if name == "queueTeleport" or name == "dynamicIsland" then continue end
        local val = flagValues[name]
        if val == nil then
            val = def.Default
        end
        -- nil means the element has no value yet (dropdown with no default),
        -- saving the string "nil" would come back as a real value later
        if val == nil then continue end
        if typeof(val) == "EnumItem" then
            val = val.Name
        elseif type(val) ~= "boolean" and type(val) ~= "number" and type(val) ~= "string" then
            val = tostring(val)
        end
        out[name] = val
    end
    return out
end

local function unpackFlags(packed)
    if type(packed) ~= "table" then return end
    for name, raw in pairs(packed) do
        if name == "queueTeleport" or name == "dynamicIsland" then continue end
        local def = flagDefs[name]
        if def then
            local val = raw
            if def.Kind == "Keybind" then
                if type(raw) == "string" then
                    val = Enum.KeyCode[raw]
                elseif typeof(raw) == "EnumItem" and raw.EnumType == Enum.KeyCode then
                    val = raw
                else
                    val = def.Default
                end
                if typeof(val) ~= "EnumItem" or val.EnumType ~= Enum.KeyCode then
                    val = nil
                end
            elseif def.Kind == "Slider" then
                if type(raw) == "number" and raw == raw then
                    val = math.clamp(math.floor(raw), def.Min, def.Max)
                else
                    val = def.Default
                end
            elseif def.Kind == "Toggle" then
                if type(raw) == "boolean" then
                    val = raw
                else
                    val = def.Default == true
                end
            elseif def.Kind == "Dropdown" then
                if type(raw) == "string" or type(raw) == "number" then
                    val = raw
                else
                    val = def.Default
                end
            elseif def.Kind == "Input" then
                if type(raw) == "string" then
                    val = raw
                elseif type(raw) == "number" then
                    val = tostring(raw)
                elseif type(def.Default) == "string" then
                    val = def.Default
                else
                    val = ""
                end
            end
            local changed = flagValues[name] ~= val
            flagValues[name] = val
            -- push into every built element sharing this flag; unbuilt ones
            -- pick it up from flagValues when their tab opens
            applyFlagObjects(name, val, true)
            -- nothing built to apply to, so the first build has to fire the
            -- callback or the feature stays off with its toggle drawn on
            if changed and not savedFlags[name] then
                local cb = flagCallbacks[name]
                if cb then
                    -- fire now so unbuilt tabs are live without a visit;
                    -- the first build then only paints, never refires
                    Library:SafeCallback(cb, val)
                else
                    flagPending[name] = true
                end
            end
        end
    end
end

-- point the config folder at another namespace: RUI/<name>/Configs. nil or an
-- empty string goes back to the shared RUI/Configs. an explicit name is used
-- exactly as given, no owner claim, no -2 suffix. returns the folder in use
function Library:SetConfigScope(name)
    configScopeLocked = true
    return applyConfigScope(name)
end

-- the scope name in use, nil when the folder is the shared RUI/Configs
function Library:GetConfigScope()
    return configScope
end

function Library:GetConfigFolder()
    return CONFIG_FOLDER
end

-- folder is optional: nil means the library default, a path means that
-- window's own folder. the Config tab always passes its folder
function Library:SaveConfig(name, folder, winObj)
    local clean = cleanCfgName(name)
    if not clean then
        self:Notify("Config", "That name has nothing usable in it.", 3)
        return false
    end

    local payload = {
        Theme = Theme.CurrentTheme,
        Flags = packFlags()
    }

    local win = winObj or self:GetWindow()
    if win and win.CollectConfig then
        local extra = win:CollectConfig()
        if type(extra) == "table" then
            for k, v in pairs(extra) do
                payload[k] = v
            end
        end
    end

    local ok = writeJson(cfgPath(clean, folder), payload)
    if ok then
        local names = readConfigIndex(folder)
        table.insert(names, clean)
        writeConfigIndex(names, folder)
        self:Notify("Config", "Saved \"" .. clean .. "\".", 3)
    else
        self:Notify("Config", "Cant write to disk here.", 4)
    end
    return ok
end

function Library:LoadConfig(name, folder, winObj)
    local clean = cleanCfgName(name)
    if not clean then
        self:Notify("Config", "That name has nothing usable in it.", 3)
        return false
    end

    local data = readJson(cfgPath(clean, folder))
    if not data then
        self:Notify("Config", "No config called \"" .. clean .. "\".", 4)
        return false
    end

    if data.Theme and Theme.Themes[data.Theme] then
        Theme:SetTheme(data.Theme)
        -- the theme also lives in ui.cfg; without this the next execute puts it
        -- back to whatever the Settings display saved last
        queueUiStateSave()
    end

    unpackFlags(data.Flags)

    local win = winObj or self:GetWindow()
    if win and win.ApplyConfig then
        pcall(function() win:ApplyConfig(data) end)
    end

    self:Notify("Config", "Loaded \"" .. clean .. "\".", 3)
    return true
end

function Library:DeleteConfig(name, folder)
    local clean = cleanCfgName(name)
    local del = delfile or deletefile
    if not clean or not del or not isfile then return false end
    local ok = pcall(function()
        if isfile(cfgPath(clean, folder)) then del(cfgPath(clean, folder)) end
    end)
    if ok then
        local keep = {}
        for _, name in ipairs(readConfigIndex(folder)) do
            if name ~= clean then table.insert(keep, name) end
        end
        writeConfigIndex(keep, folder)
        -- a deleted config must not stay the auto pick
        if readAutoName(folder) == clean then writeJson(autoFile(folder), {Name = ""}) end
        self:Notify("Config", "Deleted \"" .. clean .. "\".", 3)
    end
    return ok
end

function Library:RenameConfig(oldName, newName, folder)
    local from = cleanCfgName(oldName)
    local to = cleanCfgName(newName)
    local del = delfile or deletefile
    if not from or not isfile or not del then return false end
    if not to then
        self:Notify("Config", "That name has nothing usable in it.", 3)
        return false
    end
    if to == from then return true end
    if not isfile(cfgPath(from, folder)) then
        self:Notify("Config", "No config called \"" .. from .. "\".", 4)
        return false
    end
    if isfile(cfgPath(to, folder)) then
        self:Notify("Config", "There is already a config called \"" .. to .. "\".", 4)
        return false
    end

    -- read first: a copy of garbage is worse than a refused rename
    local data = readJson(cfgPath(from, folder))
    if not data then
        self:Notify("Config", "\"" .. from .. "\" is unreadable, not touching it.", 4)
        return false
    end
    if not writeJson(cfgPath(to, folder), data) then
        self:Notify("Config", "Cant write to disk here.", 4)
        return false
    end
    pcall(function() del(cfgPath(from, folder)) end)

    local keep = {}
    for _, name in ipairs(readConfigIndex(folder)) do
        if name ~= from then table.insert(keep, name) end
    end
    table.insert(keep, to)
    writeConfigIndex(keep, folder)
    -- the auto pick follows the rename
    if readAutoName(folder) == from then writeJson(autoFile(folder), {Name = to}) end

    self:Notify("Config", "Renamed \"" .. from .. "\" to \"" .. to .. "\".", 3)
    return true
end

-- raw entry count from the last GetConfigs scan, so the UI can say whether the
-- folder is invisible to the executor or just holds nothing it recognises
local configListingLast = 0

function Library:GetConfigs(folder)
    folder = folder or CONFIG_FOLDER
    local out = {}
    local seen = {}
    local rawCount = 0

    local function add(name)
        if type(name) ~= "string" or name == "" or seen[name] then return end
        if not configExists(name, folder) then return end
        seen[name] = true
        table.insert(out, name)
    end

    -- the index is the reliable half, the listing the fresh one
    for _, name in ipairs(readConfigIndex(folder)) do
        add(name)
    end

    local ok = pcall(function()
        -- most executors give listfolder, synapse gives listfiles, a few hand the
        -- listing back from isfolder. any of them can be absent, so try each
        local listing = nil
        if type(listfolder) == "function" then
            listing = listfolder(folder)
        end
        if type(listing) ~= "table" and type(listfiles) == "function" then
            listing = listfiles(folder)
        end
        if type(listing) ~= "table" and isfolder then
            local got = isfolder(folder)
            if type(got) == "table" then listing = got end
        end
        if type(listing) ~= "table" then return end
        for _, file in ipairs(listing) do
            rawCount = rawCount + 1
            -- some execs hand back a full path, keep the file name only
            local raw = tostring(file)
            local name = raw:match("([^/\\]+)$") or raw
            if name:lower():sub(-4) == ".cfg" then
                add(name:sub(1, -5))
            end
        end
    end)
    configListingLast = rawCount
    if not ok then rawCount = -1 end

    table.sort(out)

    -- fold whatever the listing taught us back into the index, but only when it
    -- changed and only when we found something to write
    local old = readConfigIndex(folder)
    table.sort(old)
    local changed = #old ~= #out
    if not changed then
        for i = 1, #out do
            if old[i] ~= out[i] then
                changed = true
                break
            end
        end
    end
    if changed and #out > 0 then
        writeConfigIndex(out, folder)
    end

    return out
end

function Library:GetConfigListingCount()
    return configListingLast
end

-- the config this folder applies by itself once its window exists. one name
-- per folder, stored next to the configs, so script 2 never inherits it
function Library:GetAutoConfig(folder)
    return readAutoName(folder)
end

function Library:SetAutoConfig(name, folder)
    folder = folder or CONFIG_FOLDER
    local clean = nil
    if name ~= nil and name ~= "" then
        clean = cleanCfgName(name)
        if not clean then
            self:Notify("Config", "That name has nothing usable in it.", 3)
            return false
        end
        if not configExists(clean, folder) then
            self:Notify("Config", "There is no config called \"" .. clean .. "\".", 4)
            return false
        end
    end
    if not writeJson(autoFile(folder), {Name = clean or ""}) then
        self:Notify("Config", "Cant write to disk here.", 4)
        return false
    end
    if clean then
        self:Notify("Config", "\"" .. clean .. "\" loads on start.", 3)
    else
        self:Notify("Config", "Auto-load off.", 3)
    end
    return true
end

-- run the folder's auto config against a window. called from CreateWindow
function Library:ApplyAutoConfig(folder, win)
    local name = readAutoName(folder)
    if not name then return false end
    -- the file can be gone while auto.json still names it; say nothing then,
    -- a startup warning about a config the user already deleted is noise
    if not configExists(name, folder) then return false end
    return self:LoadConfig(name, folder, win)
end

-- ============ modals ============
local modalGui = nil

local function getModalGui()
    -- dynamic top: one above every existing RUI ScreenGui, measured at
    -- open time. a fixed band failed once a stale order outlived its
    -- writer; measuring can't go stale
    local top = RUI_ORDER_BASE
    for _, c in ipairs(cons) do
        if typeof(c) == "Instance" and c:IsA("ScreenGui") and c ~= modalGui then
            top = math.max(top, c.DisplayOrder)
        end
    end
    -- floor keeps the modal above the gate band even if it opens before
    -- any window exists; the measured max handles everything after
    top = math.min(2147483646, math.max(top, RUI_ORDER_BASE + 7000) + 1)
    if modalGui and modalGui.Parent then
        modalGui.DisplayOrder = top
        return modalGui
    end
    modalGui = mk("ScreenGui", {
        Name = "RUI_Modal",
        Parent = GetHui(),
        ResetOnSpawn = false,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
        DisplayOrder = top
    })
    ProtectGui(modalGui)
    track(modalGui)
    return modalGui
end

-- opts: Title, Icon, Content, Confirm, Cancel, Danger, OnConfirm, CloseOnClickOutside
-- button icons: ConfirmIcon, CancelIcon, NextIcon, BackIcon
-- Field = {Text, Placeholder, Icon} adds one input row and hands its text to
-- OnConfirm(value). Enter in the box runs the same confirm action
-- or opts.Onboarding = { {Title, Icon, Content, Bullets, Image, Footer, OnEnter}, ... }
-- onboarding turns the modal into a paged wizard. Pages is kept as an alias.
-- CloseOnClickOutside defaults to true, set it false for forced-choice dialogs
function Library:Modal(opts)
    opts = opts or {}
    -- everything this dialog owns dies with it, not at the next Unload
    local modalCons = {}
    local function mtrack(x)
        table.insert(modalCons, x)
        return x
    end
    local parent = getModalGui()
    local pages = type(opts.Onboarding) == "table" and opts.Onboarding
        or (type(opts.Pages) == "table" and opts.Pages or nil)
    -- onboarding is a forced flow: finish it or use the close button if there is
    -- one. plain dialogs keep the old click-outside-to-dismiss behaviour.
    local closeOutside = opts.CloseOnClickOutside
    if closeOutside == nil then
        closeOutside = pages == nil
    end
    local cardW = opts.Width or (pages and 440 or 380)
    -- title, button row, the gaps between rows and the body padding
    local fixedH = pages and 136 or 118
    local pageIndex = 1
    local closed = false
    local contentReady = false
    local resizeTween = nil

    local overlay = mk("Frame", {
        Parent = parent,
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundColor3 = Color3.new(0, 0, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Active = true,
        ZIndex = 100
    })
    mtrack(overlay)

    local card = mk("CanvasGroup", {
        Parent = overlay,
        Size = UDim2.new(0, cardW, 0, 40),
        Position = UDim2.new(0.5, 0, 0.5, 0),
        AnchorPoint = Vector2.new(0.5, 0.5),
        BackgroundColor3 = Theme.Themes.Default.Container,
        BorderSizePixel = 0,
        GroupTransparency = 1,
        ClipsDescendants = true
    })
    mtrack(card)
    Theme:Register(card, "BackgroundColor3", "Container")
    mk("UICorner", {Parent = card, CornerRadius = UDim.new(0, 12)})
    -- stroke lives outside the group transparency effect, so it needs its own
    -- fade or the outline pops while the rest of the card dissolves
    local cardStroke = mk("UIStroke", {Parent = card, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 1})
    Theme:Register(cardStroke, "Color", "Border")

    -- content sits at the top, footer is anchored to the bottom edge of the card
    -- so nav never rides up and down with the page text while the card resizes
    local body = mk("Frame", { Parent = card, Size = UDim2.new(1, 0, 0, 0), BackgroundTransparency = 1 })
    local bodyLayout = mk("UIListLayout", { Parent = body, SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 12) })
    mk("UIPadding", {
        Parent = body,
        PaddingTop = UDim.new(0, 20),
        PaddingLeft = UDim.new(0, 20),
        PaddingRight = UDim.new(0, 20)
    })

    -- title + icon share a row. the body has a UIListLayout, which was
    -- overriding the icon's manual Position and drawing it over the title
    local headerRow = mk("Frame", {
        Parent = body,
        Size = UDim2.new(1, 0, 0, 24),
        BackgroundTransparency = 1,
        LayoutOrder = 1
    })
    mk("UIListLayout", {
        Parent = headerRow,
        SortOrder = Enum.SortOrder.LayoutOrder,
        FillDirection = Enum.FillDirection.Horizontal,
        VerticalAlignment = Enum.VerticalAlignment.Center,
        Padding = UDim.new(0, 9)
    })
    local headerIcon = mk("ImageLabel", {
        Parent = headerRow,
        Size = UDim2.new(0, 18, 0, 18),
        BackgroundTransparency = 1,
        ScaleType = Enum.ScaleType.Fit,
        Visible = false,
        LayoutOrder = 1
    })
    Theme:Register(headerIcon, "ImageColor3", "Accent")
    local bodyTitle = mk("TextLabel", {
        Parent = headerRow,
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1,
        Text = opts.Title or "Are you sure?",
        Font = Enum.Font.GothamBold,
        TextSize = 17,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextWrapped = true,
        LayoutOrder = 2
    })
    Theme:Register(bodyTitle, "TextColor3", "Text")
    local function applyTitleIcon(name)
        local id = iconSpec(name)
        if not id then
            headerIcon.Visible = false
            bodyTitle.Size = UDim2.new(1, 0, 1, 0)
            return
        end
        headerIcon.Image = type(id) == "table" and id.Image or id
        if type(id) == "table" and id.Offset then
            headerIcon.ImageRectOffset = id.Offset
        end
        if type(id) == "table" and id.Size then
            headerIcon.ImageRectSize = id.Size
        end
        headerIcon.Visible = true
        if opts.Danger then headerIcon.ImageColor3 = DANGER end
        bodyTitle.Size = UDim2.new(1, -27, 1, 0)
    end
    applyTitleIcon(opts.Icon)

    -- pages get rebuilt into here, normal modals just drop one copy in
    local pageArea = mk("CanvasGroup", {
        Parent = body,
        Size = UDim2.new(1, 0, 0, 0),
        BackgroundTransparency = 1,
        GroupTransparency = 0,
        LayoutOrder = 2
    })

    local footer = mk("Frame", {
        Parent = card,
        AnchorPoint = Vector2.new(0, 1),
        Position = UDim2.new(0, 0, 1, 0),
        Size = UDim2.new(1, 0, 0, 0),
        BackgroundTransparency = 1
    })
    mk("UIListLayout", {
        Parent = footer,
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 12),
        VerticalAlignment = Enum.VerticalAlignment.Bottom
    })
    mk("UIPadding", {
        Parent = footer,
        PaddingBottom = UDim.new(0, 20),
        PaddingLeft = UDim.new(0, 20),
        PaddingRight = UDim.new(0, 20)
    })

    local dotsRow = nil
    if pages then
        dotsRow = mk("Frame", {
            Parent = footer,
            Size = UDim2.new(1, 0, 0, 6),
            BackgroundTransparency = 1,
            LayoutOrder = 1
        })
        local dotsLayout = mk("UIListLayout", {
            Parent = dotsRow,
            SortOrder = Enum.SortOrder.LayoutOrder,
            Padding = UDim.new(0, 8),
            FillDirection = Enum.FillDirection.Horizontal,
            HorizontalAlignment = Enum.HorizontalAlignment.Center
        })
    end

    local btnRow = mk("Frame", {
        Parent = footer,
        Size = UDim2.new(1, 0, 0, 32),
        BackgroundTransparency = 1,
        LayoutOrder = 2
    })
    mk("UIListLayout", {
        Parent = btnRow,
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 10),
        FillDirection = Enum.FillDirection.Horizontal,
        HorizontalAlignment = Enum.HorizontalAlignment.Right
    })

    local function shut()
        if closed then return end
        closed = true
        tween(overlay, {BackgroundTransparency = 1}, 0.2)
        tween(card, {GroupTransparency = 1}, 0.2)
        tween(cardStroke, {Transparency = 1}, 0.2)
        task.delay(0.2, function()
            if overlay.Parent then overlay:Destroy() end
            for _, c in ipairs(modalCons) do
                pcall(function()
                    if typeof(c) == "RBXScriptConnection" then
                        c:Disconnect()
                    elseif typeof(c) == "Instance" and c.Parent then
                        c:Destroy()
                    end
                end)
            end
            table.clear(modalCons)
        end)
    end

    -- cb fires after the button tween, closeAfter decides whether that kills the modal
    local btnBases = {}

    local btnLabels, btnIcons = {}, {}
    local function makeBtn(text, order, tint, cb, closeAfter, iconName)
        local b = mk("TextButton", {
            Parent = btnRow,
            Size = UDim2.new(0, 92, 1, 0),
            LayoutOrder = order,
            BackgroundColor3 = tint or Theme.Themes.Default.Container,
            BorderSizePixel = 0,
            Text = "",
            AutoButtonColor = false
        })
        local bRow = mk("Frame", {
            Parent = b,
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundTransparency = 1
        })
        mk("UIListLayout", {
            Parent = bRow,
            SortOrder = Enum.SortOrder.LayoutOrder,
            FillDirection = Enum.FillDirection.Horizontal,
            VerticalAlignment = Enum.VerticalAlignment.Center,
            HorizontalAlignment = iconName and Enum.HorizontalAlignment.Left or Enum.HorizontalAlignment.Center,
            Padding = UDim.new(0, 8)
        })
        mk("UIPadding", {
            Parent = bRow,
            PaddingLeft = UDim.new(0, iconName and 10 or 6),
            PaddingRight = UDim.new(0, 8)
        })
        if iconName then
            btnIcons[b] = mkIcon(iconName, bRow, 14, tint and nil or "Text", {
                LayoutOrder = 1,
                ImageTransparency = 0.1
            })
            if tint and btnIcons[b] then
                -- on a coloured button the icon must contrast with the FILL,
                -- not match it: use the same ink as the label (the theme
                -- background), otherwise a red icon vanishes on a red pill
                pinIconColor(btnIcons[b], Theme.Themes.Default.Background)
            end
        end
        local bLabel = mk("TextLabel", {
            Parent = bRow,
            Size = UDim2.new(1, iconName and -22 or 0, 1, 0),
            BackgroundTransparency = 1,
            Text = text,
            Font = Enum.Font.GothamMedium,
            TextSize = 12,
            TextXAlignment = Enum.TextXAlignment.Left,
            LayoutOrder = 2,
            TextColor3 = tint and Theme.Themes.Default.Background or Theme.Themes.Default.Text
        })
        Theme:Register(bLabel, "TextColor3", tint and "Background" or "Text")
        btnLabels[b] = bLabel
        mk("UICorner", {Parent = b, CornerRadius = UDim.new(0, 8)})
        -- base is mutable, paged buttons swap between container and accent as
        -- the page changes. hover states are derived from it on the fly so a
        -- page swap never leaves a stale accent stuck underneath the cursor.
        btnBases[b] = tint or Theme.Themes.Default.Container
        local function hoverCol()
            return btnBases[b]:Lerp(Color3.new(1, 1, 1), 0.15)
        end
        local function clickCol()
            return btnBases[b]:Lerp(Color3.new(0, 0, 0), 0.15)
        end
        mtrack(b.MouseEnter:Connect(function() tween(b, {BackgroundColor3 = hoverCol()}, 0.15) end))
        mtrack(b.MouseLeave:Connect(function() tween(b, {BackgroundColor3 = btnBases[b]}, 0.15) end))
        mtrack(b.MouseButton1Down:Connect(function() tween(b, {BackgroundColor3 = clickCol()}, 0.1) end))
        mtrack(b.MouseButton1Up:Connect(function() tween(b, {BackgroundColor3 = hoverCol()}, 0.1) end))
        mtrack(b.MouseButton1Click:Connect(function()
            if closeAfter ~= false then
                shut()
            end
            if cb then pcall(cb) end
        end))
        mtrack(b)
        return b
    end

    local renderPage, nextBtn, backBtn
    -- set by renderPage when the current page asks for a text field, read by
    -- the confirm path and by Enter inside the box
    local fieldTextBox = nil
    local confirmAction = nil
    local confirmFired = false

    renderPage = function()
        -- fade the old page out while the card eases to the new height, then
        -- fade the new one in. swapping content at full opacity made every
        -- height change look like a snap even when card.Size was tweened.
        if contentReady then
            pageArea.GroupTransparency = 1
        end

        -- build the new content off-parent first, then swap in one shot. the old
        -- version cleared pageArea first, AbsoluteContentSize hit zero for a
        -- frame, and the card + dim flashed while they shrank and grew back
        local staging = mk("Frame", {
            Size = UDim2.new(1, 0, 0, 0),
            AutomaticSize = Enum.AutomaticSize.Y,
            BackgroundTransparency = 1
        })
        local stagedLayout = mk("UIListLayout", {
            Parent = staging,
            SortOrder = Enum.SortOrder.LayoutOrder,
            Padding = UDim.new(0, 10)
        })
        local stagedH = 0
        local function addStagedText(text, size, key, order)
            if not text or text == "" then return end
            local bounds = TextService:GetTextSize(tostring(text), size, Enum.Font.GothamMedium, Vector2.new(cardW - 40, math.huge))
            local h = math.max(size + 4, bounds.Y + 4)
            local label = mk("TextLabel", {
                Parent = staging,
                Size = UDim2.new(1, 0, 0, h),
                BackgroundTransparency = 1,
                Text = tostring(text),
                Font = Enum.Font.GothamMedium,
                TextSize = size,
                TextWrapped = true,
                TextXAlignment = Enum.TextXAlignment.Left,
                LayoutOrder = order
            })
            Theme:Register(label, "TextColor3", key)
            stagedH = stagedH + h + 10
        end

        local page
        if pages then
            page = pages[pageIndex] or {}
            bodyTitle.Text = page.Title or opts.Title or "Welcome"
            applyTitleIcon(page.Icon or opts.Icon)
        else
            applyTitleIcon(opts.Icon)
            page = opts
        end

        if page.Image then
            local img = mk("ImageLabel", {
                Parent = staging,
                Size = UDim2.new(0, 96, 0, 96),
                BackgroundTransparency = 1,
                Image = tostring(page.Image),
                ScaleType = Enum.ScaleType.Fit,
                LayoutOrder = 1
            })
            mk("UICorner", {Parent = img, CornerRadius = UDim.new(0, 10)})
            stagedH = stagedH + 96 + 10
        end

        addStagedText(page.Content, page.Image and 14 or 15, "SubText", 2)

        -- optional single line input. the value comes back as the first argument
        -- of OnConfirm, so a dialog can ask for a name without its own overlay
        fieldTextBox = nil
        if page.Field then
            local f = page.Field
            local fieldH = 34
            local box = mk("Frame", {
                Parent = staging,
                Size = UDim2.new(1, 0, 0, fieldH),
                BackgroundColor3 = Theme.Themes.Default.Container,
                BorderSizePixel = 0,
                LayoutOrder = 3
            })
            Theme:Register(box, "BackgroundColor3", "Container")
            mk("UICorner", {Parent = box, CornerRadius = UDim.new(0, 8)})
            Theme:Register(mk("UIStroke", {
                Parent = box, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.5
            }), "Color", "Border")
            local textPad = 12
            if f.Icon then
                mkIcon(f.Icon, box, 14, "SubText", {Position = UDim2.new(0, 10, 0.5, -7), ImageTransparency = 0.15})
                textPad = 32
            end
            fieldTextBox = mk("TextBox", {
                Parent = box,
                Position = UDim2.new(0, textPad, 0, 0),
                Size = UDim2.new(1, -textPad - 10, 1, 0),
                BackgroundTransparency = 1,
                Text = tostring(f.Text or ""),
                PlaceholderText = tostring(f.Placeholder or ""),
                PlaceholderColor3 = Theme.Themes.Default.SubText,
                Font = Enum.Font.GothamMedium,
                TextSize = 13,
                TextXAlignment = Enum.TextXAlignment.Left,
                ClearTextOnFocus = false
            })
            Theme:Register(fieldTextBox, "TextColor3", "Text")
            if f.MaxLength then
                local max = math.floor(tonumber(f.MaxLength) or 0)
                if max > 0 then fieldTextBox.MaxLength = max end
            end
            stagedH = stagedH + fieldH + 10
            mtrack(fieldTextBox.FocusLost:Connect(function(enterPressed)
                if enterPressed and confirmAction then
                    pcall(confirmAction)
                end
            end))
            task.defer(function()
                if fieldTextBox and fieldTextBox.Parent then
                    pcall(function() fieldTextBox:CaptureFocus() end)
                end
            end)
        end

        if type(page.Bullets) == "table" then
            for i, line in ipairs(page.Bullets) do
                addStagedText("- " .. tostring(line), 13, "SubText", 2 + i)
            end
        end

        addStagedText(page.Footer, 12, "Accent", 99)

        -- swap parents, old children go only after the new ones are in place
        for _, child in ipairs(pageArea:GetChildren()) do
            if child:IsA("GuiObject") then child:Destroy() end
        end
        pageArea.Size = UDim2.new(1, 0, 0, math.max(0, stagedH - 10))
        staging.Parent = pageArea

        if dotsRow then
            for _, dot in ipairs(dotsRow:GetChildren()) do
                if dot:IsA("Frame") then dot:Destroy() end
            end
            for i = 1, #pages do
                local dot = mk("Frame", {
                    Parent = dotsRow,
                    Size = UDim2.new(0, i == pageIndex and 14 or 6, 0, 6),
                    BackgroundColor3 = i == pageIndex and Theme.Themes.Default.Accent or Theme.Themes.Default.Border,
                    BackgroundTransparency = i == pageIndex and 0 or 0.4,
                    LayoutOrder = i
                })
                mk("UICorner", {Parent = dot, CornerRadius = UDim.new(1, 0)})
                Theme:Register(dot, "BackgroundColor3", i == pageIndex and "Accent" or "Border")
            end
        end

        if backBtn and pages then
            -- on page one it stays but reads as disabled, no jump in the button row
            local canBack = pageIndex > 1
            backBtn.Active = canBack
            if btnLabels[backBtn] then
                btnLabels[backBtn].TextTransparency = canBack and 0 or 0.5
            end
            if btnIcons[backBtn] then
                btnIcons[backBtn].ImageTransparency = canBack and 0.1 or 0.5
            end
            backBtn.BackgroundTransparency = canBack and 0 or 0.6
        end
        if nextBtn and pages then
            local finishPage = pageIndex == #pages
            local nextLabel = btnLabels[nextBtn]
            if nextLabel then
                nextLabel.Text = finishPage and (opts.Finish or "Finish") or (opts.Next or "Next")
                nextLabel.TextColor3 = finishPage and Theme.Themes.Default.Background or Theme.Themes.Default.Text
                Theme:Register(nextLabel, "TextColor3", finishPage and "Background" or "Text")
            end
            if btnIcons[nextBtn] then
                if finishPage then
                    -- filled button: icon takes the label ink, not the fill
                    pinIconColor(btnIcons[nextBtn], Theme.Themes.Default.Background)
                else
                    unpinIconColor(btnIcons[nextBtn])
                    Theme:Register(btnIcons[nextBtn], "ImageColor3", "Text")
                end
            end
            local base = finishPage and Theme.Themes.Default.Accent or Theme.Themes.Default.Container
            btnBases[nextBtn] = base
            if contentReady then
                tween(nextBtn, {BackgroundColor3 = base}, 0.2)
            else
                nextBtn.BackgroundColor3 = base
            end
        end

        -- the staging frame is measured by hand so the target is known before
        -- Roblox updates any layout, no waiting a frame and snapping into place
        local pageH = math.max(0, stagedH - 10)
        body.Size = UDim2.new(1, 0, 0, 56 + pageH)
        footer.Size = UDim2.new(1, 0, 0, pages and 70 or 52)
        local targetH = math.max(180, fixedH + pageH)

        if not contentReady then
            card.Size = UDim2.new(0, cardW, 0, targetH)
            contentReady = true
        else
            if resizeTween then
                resizeTween:Cancel()
            end
            resizeTween = tween(card, {Size = UDim2.new(0, cardW, 0, targetH)}, 0.3, Enum.EasingStyle.Quint)
        end

        tween(pageArea, {GroupTransparency = 0}, 0.22, Enum.EasingStyle.Quad)

        if page.OnEnter then
            pcall(page.OnEnter)
        end
        if opts.OnPage then
            pcall(opts.OnPage, page, pageIndex)
        end
    end

    if pages then
        if opts.Cancel ~= false then
            makeBtn(opts.Cancel or "Close", 1, nil, nil, true, opts.CancelIcon or "x")
        end
        backBtn = makeBtn("Back", 2, nil, function()
            if pageIndex > 1 then
                pageIndex = pageIndex - 1
                renderPage()
            end
        end, false, opts.BackIcon or "arrow-left")

        nextBtn = makeBtn(opts.Next or "Next", 3, Theme.Themes.Default.Accent, function()
            if pageIndex < #pages then
                pageIndex = pageIndex + 1
                renderPage()
            else
                shut()
                if opts.OnConfirm then pcall(opts.OnConfirm) end
            end
        end, false, opts.NextIcon or "arrow-right")
    else
        -- clicking confirm and pressing Enter in the field both land here, and
        -- only the first one counts. closeAfter is off because this closes it
        confirmAction = function()
            if confirmFired then return end
            confirmFired = true
            -- read before the teardown, the box may already be destroyed by the
            -- time the callback runs
            local value = fieldTextBox and fieldTextBox.Text or nil
            shut()
            if opts.OnConfirm then pcall(opts.OnConfirm, value) end
        end
        if opts.Cancel then
            makeBtn(opts.Cancel, 1, nil, nil, true, opts.CancelIcon or "x")
        end
        makeBtn(opts.Confirm or "Confirm", 2, opts.Danger and DANGER or Theme.Themes.Default.Accent, confirmAction, false, opts.ConfirmIcon or "check")
    end

    renderPage()

    -- clicking the dark bit counts as cancel, way less annoying than a forced
    -- choice. no more InputObject.Target (that property got removed), sample
    -- the pointer position against the card's screen rect instead
    mtrack(UserInputService.InputBegan:Connect(function(input)
        if closed then return end
        if pages then
            if input.KeyCode == Enum.KeyCode.Left then
                -- sink at the edges too, otherwise the game walks while paging
                pcall(function() input:SinkInput() end)
                if pageIndex > 1 then
                    pageIndex = pageIndex - 1
                    renderPage()
                end
                return
            end
            if input.KeyCode == Enum.KeyCode.Right then
                pcall(function() input:SinkInput() end)
                if pageIndex < #pages then
                    pageIndex = pageIndex + 1
                    renderPage()
                end
                return
            end
        end
        if not closeOutside then return end
        if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then return end
        local abs = card.AbsolutePosition
        local sz = card.AbsoluteSize
        local px, py = input.Position.X, input.Position.Y
        if px < abs.X or px > abs.X + sz.X or py < abs.Y or py > abs.Y + sz.Y then
            shut()
        end
    end))

    tween(overlay, {BackgroundTransparency = 0.5}, 0.25)
    tween(card, {GroupTransparency = 0}, 0.3, Enum.EasingStyle.Quint)
    tween(cardStroke, {Transparency = 0.5}, 0.3, Enum.EasingStyle.Quint)
end

-- game detail dialog: artwork, script info and one action. no code preview.
-- opts: Title, Desc, Info, Icon, Image, ScriptImage, Creator, PlaceId,
--       OnLoad, Addons = {{Name, Icon, Callback}}, OnClose
function Library:GameModal(opts)
    opts = opts or {}
    local parent = getModalGui()
    local owned = {}
    local function own(x)
        table.insert(owned, x)
        return x
    end
    local closed = false
    local CARD_W, CARD_H = 440, 500

    local overlay = own(mk("Frame", {
        Parent = parent,
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundColor3 = Color3.new(0, 0, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Active = true,
        ZIndex = 100
    }))
    local card = own(mk("CanvasGroup", {
        Parent = overlay,
        Size = UDim2.new(0, CARD_W, 0, CARD_H),
        Position = UDim2.new(0.5, 0, 0.5, 0),
        AnchorPoint = Vector2.new(0.5, 0.5),
        BackgroundColor3 = Theme.Themes.Default.Background,
        BorderSizePixel = 0,
        GroupTransparency = 1,
        ClipsDescendants = true
    }))
    Theme:Register(card, "BackgroundColor3", "Background")
    mk("UICorner", {Parent = card, CornerRadius = UDim.new(0, 18)})
    local stroke = own(mk("UIStroke", {
        Parent = card, Thickness = 1,
        Color = Theme.Themes.Default.Border, Transparency = 1
    }))
    Theme:Register(stroke, "Color", "Border")

    local function shut()
        if closed then return end
        closed = true
        tween(overlay, {BackgroundTransparency = 1}, 0.2)
        tween(card, {GroupTransparency = 1}, 0.2)
        tween(stroke, {Transparency = 1}, 0.2)
        task.delay(0.22, function()
            if overlay.Parent then overlay:Destroy() end
            for _, c in ipairs(owned) do
                pcall(function()
                    if typeof(c) == "RBXScriptConnection" then
                        c:Disconnect()
                    elseif typeof(c) == "Instance" and c.Parent then
                        c:Destroy()
                    end
                end)
            end
            table.clear(owned)
            if opts.OnClose then pcall(opts.OnClose) end
        end)
    end

    -- ---- top bar ----
    local placeChip = mk("Frame", {
        Parent = card,
        Position = UDim2.new(0, 16, 0, 12),
        Size = UDim2.new(0, 108, 0, 22),
        BackgroundColor3 = Theme.Themes.Default.Section,
        BorderSizePixel = 0
    })
    Theme:Register(placeChip, "BackgroundColor3", "Section")
    mk("UICorner", {Parent = placeChip, CornerRadius = UDim.new(0, 8)})
    mkIcon("coins", placeChip, 12, "Accent", {Position = UDim2.new(0, 7, 0.5, -6), ImageTransparency = 0.1})
    local placeLbl = mk("TextLabel", {
        Parent = placeChip,
        Position = UDim2.new(0, 24, 0, 0),
        Size = UDim2.new(1, -30, 1, 0),
        BackgroundTransparency = 1,
        Text = "# " .. tostring(opts.PlaceId or "-"),
        Font = Enum.Font.GothamBold,
        TextSize = 10,
        TextXAlignment = Enum.TextXAlignment.Left
    })
    Theme:Register(placeLbl, "TextColor3", "SubText")

    local closeBtn = mk("TextButton", {
        Parent = card,
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, -16, 0, 12),
        Size = UDim2.new(0, 28, 0, 24),
        BackgroundColor3 = Theme.Themes.Default.Section,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false
    })
    Theme:Register(closeBtn, "BackgroundColor3", "Section")
    mk("UICorner", {Parent = closeBtn, CornerRadius = UDim.new(0, 8)})
    mkIcon("x", closeBtn, 12, "SubText", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0.5, 0),
        ImageTransparency = 0.2
    })
    own(closeBtn.MouseButton1Click:Connect(shut))

    -- ---- banner ----
    local banner = mk("Frame", {
        Parent = card,
        Position = UDim2.new(0, 16, 0, 44),
        Size = UDim2.new(1, -32, 0, 166),
        BackgroundColor3 = Theme.Themes.Default.Container,
        BorderSizePixel = 0,
        ClipsDescendants = true
    })
    Theme:Register(banner, "BackgroundColor3", "Container")
    mk("UICorner", {Parent = banner, CornerRadius = UDim.new(0, 12)})
    -- the glyph stays underneath so a CDN URL that fails to load leaves a
    -- finished-looking banner instead of a blank box
    mkIcon(opts.Icon or "gamepad-2", banner, 72, "Accent", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0.5, 0),
        ImageTransparency = 0.35
    })
    local image = imageId(opts.Image)
    if image then
        local bannerImg = mk("ImageLabel", {
            Parent = banner,
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundTransparency = 1,
            Image = image,
            ScaleType = Enum.ScaleType.Crop
        })
        Theme:Register(mk("UIStroke", {
            Parent = bannerImg, Thickness = 1,
            Color = Theme.Themes.Default.Border, Transparency = 0.6
        }), "Color", "Border")
    end
    local scrim = mk("Frame", {
        Parent = banner,
        Size = UDim2.new(1, 0, 0, 74),
        Position = UDim2.new(0, 0, 1, -74),
        BackgroundColor3 = Color3.new(0, 0, 0),
        BackgroundTransparency = 0.35,
        BorderSizePixel = 0
    })
    mk("UICorner", {Parent = scrim, CornerRadius = UDim.new(0, 12)})
    local bannerTitle = mk("TextLabel", {
        Parent = scrim,
        Position = UDim2.new(0, 14, 0, 12),
        Size = UDim2.new(1, -28, 0, 40),
        BackgroundTransparency = 1,
        Text = opts.Title or opts.Name or "Game",
        Font = Enum.Font.GothamBold,
        TextSize = 26,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextWrapped = true
    })
    Theme:Register(bannerTitle, "TextColor3", "Text")

    -- ---- script block ----
    local scriptRow = mk("Frame", {
        Parent = card,
        Position = UDim2.new(0, 16, 0, 222),
        Size = UDim2.new(1, -32, 0, 52),
        BackgroundTransparency = 1
    })
    local scriptIcon = imageId(opts.ScriptImage or opts.Icon)
    if scriptIcon then
        local thumb = mk("ImageLabel", {
            Parent = scriptRow,
            Size = UDim2.new(0, 44, 0, 44),
            BackgroundColor3 = Theme.Themes.Default.Section,
            BorderSizePixel = 0,
            Image = scriptIcon,
            ScaleType = Enum.ScaleType.Fit
        })
        Theme:Register(thumb, "BackgroundColor3", "Section")
        mk("UICorner", {Parent = thumb, CornerRadius = UDim.new(0, 8)})
    end
    local scriptTitle = mk("TextLabel", {
        Parent = scriptRow,
        Position = UDim2.new(0, 54, 0, 2),
        Size = UDim2.new(1, -54, 0, 24),
        BackgroundTransparency = 1,
        Text = opts.ScriptTitle or ((opts.Name or "Script") .. " - Script"),
        Font = Enum.Font.GothamBold,
        TextSize = 15,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd
    })
    Theme:Register(scriptTitle, "TextColor3", "Text")
    local scriptBy = mk("TextLabel", {
        Parent = scriptRow,
        Position = UDim2.new(0, 54, 0, 28),
        Size = UDim2.new(1, -54, 0, 16),
        BackgroundTransparency = 1,
        Text = opts.Creator or "Ren",
        Font = Enum.Font.GothamMedium,
        TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left
    })
    Theme:Register(scriptBy, "TextColor3", "SubText")

    -- ---- primary action ----
    local here = opts.PlaceId and game.PlaceId == opts.PlaceId
    local action = mk("TextButton", {
        Parent = card,
        Position = UDim2.new(0, 16, 0, 286),
        Size = UDim2.new(1, -32, 0, 40),
        BackgroundColor3 = Theme.Themes.Default.Accent,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false
    })
    Theme:Register(action, "BackgroundColor3", "Accent")
    mk("UICorner", {Parent = action, CornerRadius = UDim.new(0, 9)})
    local actionRow = mk("Frame", {
        Parent = action, Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1
    })
    mk("UIListLayout", {
        Parent = actionRow,
        FillDirection = Enum.FillDirection.Horizontal,
        VerticalAlignment = Enum.VerticalAlignment.Center,
        HorizontalAlignment = Enum.HorizontalAlignment.Center,
        Padding = UDim.new(0, 8)
    })
    local playIcon = mkIcon("play", actionRow, 13, "Background", {LayoutOrder = 1})
    if playIcon then pinIconColor(playIcon, Theme.Themes.Default.Background) end
    local actionLbl = mk("TextLabel", {
        Parent = actionRow,
        Size = UDim2.new(0, 90, 0, 20),
        BackgroundTransparency = 1,
        Text = here and "Load" or "Join game",
        Font = Enum.Font.GothamBold,
        TextSize = 13,
        TextXAlignment = Enum.TextXAlignment.Left,
        LayoutOrder = 2
    })
    Theme:Register(actionLbl, "TextColor3", "Background")
    own(action.MouseEnter:Connect(function() tween(action, {BackgroundColor3 = Theme.Themes.Default.Accent:Lerp(Color3.new(1, 1, 1), 0.12)}, 0.15) end))
    own(action.MouseLeave:Connect(function() tween(action, {BackgroundColor3 = Theme.Themes.Default.Accent}, 0.15) end))
    own(action.MouseButton1Click:Connect(function()
        if not here then
            pcall(function() fwTeleport("Teleport", opts.PlaceId) end)
            shut()
            return
        end
        shut()
        if opts.OnLoad then
            task.defer(function() pcall(opts.OnLoad) end)
        end
    end))

    -- ---- secondary icon buttons ----
    local actions = {
        {"copy", "Copy link", function()
            copyToClipboard(opts.Url or "")
            notifs:Notify("Game", "Script link copied.", 2)
        end},
        {"bookmark", "Save", function()
            notifs:Notify("Game", "Saved to your list.", 2)
        end},
        {"link-2", "Open", function()
            pcall(function()
                if setclipboard then setclipboard(opts.Url or "") end
            end)
            notifs:Notify("Game", "Link ready to paste.", 2)
        end}
    }
    for i, data in ipairs(actions) do
        local btn = mk("TextButton", {
            Parent = card,
            Position = UDim2.new(0, 16 + (i - 1) * 44, 0, 336),
            Size = UDim2.new(0, 36, 0, 32),
            BackgroundColor3 = Theme.Themes.Default.Section,
            BorderSizePixel = 0,
            Text = "",
            AutoButtonColor = false
        })
        Theme:Register(btn, "BackgroundColor3", "Section")
        mk("UICorner", {Parent = btn, CornerRadius = UDim.new(0, 8)})
        mkIcon(data[1], btn, 14, "SubText", {
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.new(0.5, 0, 0.5, 0),
            ImageTransparency = 0.15
        })
        own(btn.MouseButton1Click:Connect(data[3]))
    end

    -- ---- add-ons ----
    local addOns = opts.Addons or {}
    if #addOns > 0 then
        local addLbl = mk("TextLabel", {
            Parent = card,
            Position = UDim2.new(0, 16, 0, 382),
            Size = UDim2.new(1, -32, 0, 18),
            BackgroundTransparency = 1,
            Text = "Add-ons",
            Font = Enum.Font.GothamBold,
            TextSize = 12,
            TextXAlignment = Enum.TextXAlignment.Left
        })
        Theme:Register(addLbl, "TextColor3", "SubText")
        for i, addon in ipairs(addOns) do
            local chip = mk("TextButton", {
                Parent = card,
                Position = UDim2.new(0, 16 + (i - 1) * 102, 0, 404),
                Size = UDim2.new(0, 96, 0, 28),
                BackgroundColor3 = Theme.Themes.Default.Section,
                BorderSizePixel = 0,
                Text = "",
                AutoButtonColor = false
            })
            Theme:Register(chip, "BackgroundColor3", "Section")
            mk("UICorner", {Parent = chip, CornerRadius = UDim.new(0, 7)})
            mkIcon(addon.Icon or "sparkles", chip, 12, "Accent", {
                Position = UDim2.new(0, 8, 0.5, -6),
                ImageTransparency = 0.1
            })
            local chipLbl = mk("TextLabel", {
                Parent = chip,
                Position = UDim2.new(0, 24, 0, 0),
                Size = UDim2.new(1, -28, 1, 0),
                BackgroundTransparency = 1,
                Text = addon.Name or "Add-on",
                Font = Enum.Font.GothamMedium,
                TextSize = 10,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextTruncate = Enum.TextTruncate.AtEnd
            })
            Theme:Register(chipLbl, "TextColor3", "Text")
            own(chip.MouseButton1Click:Connect(function()
                if addon.Callback then pcall(addon.Callback) end
            end))
        end
    end

    -- ---- script info ----
    local infoY = (#addOns > 0) and 442 or 382
    local infoBox = mk("Frame", {
        Parent = card,
        Position = UDim2.new(0, 16, 0, infoY),
        Size = UDim2.new(1, -32, 0, CARD_H - infoY - 16),
        BackgroundColor3 = Theme.Themes.Default.Section,
        BorderSizePixel = 0
    })
    Theme:Register(infoBox, "BackgroundColor3", "Section")
    mk("UICorner", {Parent = infoBox, CornerRadius = UDim.new(0, 9)})
    mk("UIPadding", {
        Parent = infoBox,
        PaddingTop = UDim.new(0, 10), PaddingBottom = UDim.new(0, 8),
        PaddingLeft = UDim.new(0, 12), PaddingRight = UDim.new(0, 12)
    })
    local infoTitle = mk("TextLabel", {
        Parent = infoBox,
        Size = UDim2.new(1, 0, 0, 16),
        BackgroundTransparency = 1,
        Text = "Script Info",
        Font = Enum.Font.GothamBold,
        TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left
    })
    Theme:Register(infoTitle, "TextColor3", "Accent")
    local infoText = mk("TextLabel", {
        Parent = infoBox,
        Position = UDim2.new(0, 12, 0, 24),
        Size = UDim2.new(1, -24, 1, -26),
        BackgroundTransparency = 1,
        Text = opts.Info or opts.Desc or "No script info provided.",
        Font = Enum.Font.GothamMedium,
        TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        TextWrapped = true
    })
    Theme:Register(infoText, "TextColor3", "SubText")

    own(UserInputService.InputBegan:Connect(function(input)
        if closed then return end
        if input.KeyCode == Enum.KeyCode.Escape then
            shut()
            return
        end
        if input.UserInputType ~= Enum.UserInputType.MouseButton1 and input.UserInputType ~= Enum.UserInputType.Touch then return end
        local abs = card.AbsolutePosition
        local sz = card.AbsoluteSize
        local px, py = input.Position.X, input.Position.Y
        if px < abs.X or px > abs.X + sz.X or py < abs.Y or py > abs.Y + sz.Y then
            shut()
        end
    end))

    tween(overlay, {BackgroundTransparency = 0.5}, 0.25)
    tween(card, {GroupTransparency = 0}, 0.3, Enum.EasingStyle.Quint)
    tween(stroke, {Transparency = 0.5}, 0.3, Enum.EasingStyle.Quint)
    return card
end

-- opts: Icon, Confirm, ConfirmIcon, Cancel, CancelIcon, Danger, Width,
-- CloseOnClickOutside. Cancel = false drops the cancel button, so nil and
-- false have to stay apart here
function Library:Confirm(title, content, onConfirm, opts)
    opts = opts or {}
    local cancel = opts.Cancel
    if cancel == nil then cancel = "Cancel" end
    return self:Modal({
        Title = title,
        Icon = opts.Icon or "triangle-alert",
        Content = content,
        Width = opts.Width,
        Confirm = opts.Confirm or "Yes",
        ConfirmIcon = opts.ConfirmIcon or "check",
        Cancel = cancel,
        CancelIcon = opts.CancelIcon or "x",
        Danger = opts.Danger,
        CloseOnClickOutside = opts.CloseOnClickOutside,
        OnConfirm = onConfirm
    })
end

-- one text field dialog. opts: Title, Content, Icon, Text, Placeholder,
-- FieldIcon, FieldMax, Confirm, ConfirmIcon, Cancel, CancelIcon, Danger, Width,
-- OnConfirm(value). the value is whatever was in the box when it was accepted
-- Icon / FieldIcon take a name from GetIcons(), a name from AddIcons, an
-- rbxassetid:// url or a sheet table, same as every other icon slot. Cancel
-- left nil keeps the Cancel button, Cancel = false removes it
function Library:Prompt(opts)
    opts = opts or {}
    local cancel = opts.Cancel
    if cancel == nil then cancel = "Cancel" end
    return self:Modal({
        Title = opts.Title or "Enter a value",
        Icon = opts.Icon or "pencil",
        Content = opts.Content,
        Width = opts.Width,
        Field = {
            Text = opts.Text,
            Placeholder = opts.Placeholder,
            Icon = opts.FieldIcon or "file-text",
            MaxLength = opts.FieldMax
        },
        Confirm = opts.Confirm or "Apply",
        ConfirmIcon = opts.ConfirmIcon or "check",
        Cancel = cancel,
        CancelIcon = opts.CancelIcon or "x",
        Danger = opts.Danger,
        CloseOnClickOutside = opts.CloseOnClickOutside,
        OnConfirm = opts.OnConfirm
    })
end

-- opts: Icon, Confirm, ConfirmIcon, Width
function Library:Alert(title, content, opts)
    opts = opts or {}
    return self:Modal({
        Title = title,
        Icon = opts.Icon or "info",
        Content = content,
        Width = opts.Width,
        Confirm = opts.Confirm or "Ok",
        ConfirmIcon = opts.ConfirmIcon or "check"
    })
end

-- onboarding is just a modal with pages, this sets the friendly defaults
function Library:Onboarding(title, pages, onFinish)
    return self:Modal({
        Title = title or "Welcome",
        Icon = "sparkles",
        Onboarding = pages,
        Next = "Next",
        Finish = "Done",
        Cancel = "Close",
        OnConfirm = onFinish
    })
end

-- the discord card: banner, mark, the short story and one wide button. built
-- from the same tokens as everything else so it reads as part of the hud
function Library:DiscordCard(link)
    link = link or "https://discord.com/invite/3HW9dKgsZy"
    local parent = getModalGui()
    local CARD_W = 340
    local CARD_H = 342
    local PAD = 20
    local owned = {}
    local closed = false
    local function ctrack(x)
        table.insert(owned, x)
        return x
    end

    local overlay = mk("Frame", {
        Parent = parent,
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundColor3 = Color3.new(0, 0, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Active = true,
        ZIndex = 100
    })
    ctrack(overlay)

    local card = mk("CanvasGroup", {
        Parent = overlay,
        Size = UDim2.new(0, CARD_W, 0, CARD_H),
        Position = UDim2.new(0.5, 0, 0.5, 12),
        AnchorPoint = Vector2.new(0.5, 0.5),
        BackgroundColor3 = Theme.Themes.Default.Container,
        BorderSizePixel = 0,
        GroupTransparency = 1,
        ClipsDescendants = true,
        Active = true,
        ZIndex = 101
    })
    ctrack(card)
    Theme:Register(card, "BackgroundColor3", "Container")
    mk("UICorner", {Parent = card, CornerRadius = UDim.new(0, 14)})
    local cardStroke = mk("UIStroke", {
        Parent = card, Thickness = 1,
        Color = Theme.Themes.Default.Border, Transparency = 1
    })
    Theme:Register(cardStroke, "Color", "Border")

    -- close sits on the card, not the overlay: the outside press is the accidental
    -- dismissal, this is the deliberate one
    local closeBtn = mk("TextButton", {
        Parent = card,
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, -10, 0, 10),
        Size = UDim2.new(0, 26, 0, 26),
        BackgroundColor3 = Theme.Themes.Default.Section,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 105
    })
    Theme:Register(closeBtn, "BackgroundColor3", "Section")
    mk("UICorner", {Parent = closeBtn, CornerRadius = UDim.new(0, 8)})
    local closeGlyph = mkIcon("x", closeBtn, 14, "SubText", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0.5, 0),
        ImageTransparency = 0.15,
        ZIndex = 106
    })

    -- banner: hub artwork cropped to the strip, card corners clip it
    local bannerImg = mk("ImageLabel", {
        Parent = card,
        Size = UDim2.new(1, 0, 0, 110),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Image = FINWARE_HUB_BANNER,
        ScaleType = Enum.ScaleType.Crop
    })

    -- the app mark straddles the banner edge like a store card, on a plate the
    -- color of the card body so it reads as one piece with the popup
    local markRing = mk("Frame", {
        Parent = card,
        Size = UDim2.new(0, 72, 0, 72),
        Position = UDim2.new(0, PAD - 4, 0, 74),
        BorderSizePixel = 0,
        ZIndex = 101
    })
    Theme:Register(markRing, "BackgroundColor3", "Container")
    mk("UICorner", {Parent = markRing, CornerRadius = UDim.new(0, 20)})
    Theme:Register(mk("UIStroke", {
        Parent = markRing, Thickness = 1,
        Color = Theme.Themes.Default.Border, Transparency = 0.45
    }), "Color", "Border")
    local mark = mk("ImageLabel", {
        Parent = card,
        Size = UDim2.new(0, 64, 0, 64),
        Position = UDim2.new(0, PAD, 0, 78),
        BackgroundTransparency = 1,
        Image = FINWARE_LOGO,
        ScaleType = Enum.ScaleType.Fit,
        ZIndex = 102
    })
    mk("UICorner", {Parent = mark, CornerRadius = UDim.new(0, 16)})

    -- phones get the same card scaled down rather than a card that hangs off
    -- the bottom of the screen
    local viewport = (Workspace.CurrentCamera and Workspace.CurrentCamera.ViewportSize) or Vector2.new(1920, 1080)
    if viewport.Y - 40 < CARD_H then
        local cardScale = mk("UIScale", { Parent = card })
        cardScale.Scale = math.max(0.78, (viewport.Y - 40) / CARD_H)
    end

    local nameRow = mk("Frame", {
        Parent = card,
        Position = UDim2.new(0, PAD, 0, 150),
        Size = UDim2.new(1, -PAD * 2, 0, 24),
        BackgroundTransparency = 1
    })
    mk("UIListLayout", {
        Parent = nameRow,
        FillDirection = Enum.FillDirection.Horizontal,
        VerticalAlignment = Enum.VerticalAlignment.Center,
        Padding = UDim.new(0, 7)
    })
    local nameLbl = mk("TextLabel", {
        Parent = nameRow,
        Size = UDim2.new(0, 0, 1, 0),
        AutomaticSize = Enum.AutomaticSize.X,
        BackgroundTransparency = 1,
        Text = "FinWare",
        Font = Enum.Font.GothamBold,
        TextSize = 19,
        TextXAlignment = Enum.TextXAlignment.Left,
        LayoutOrder = 1
    })
    Theme:Register(nameLbl, "TextColor3", "Text")
    mkIcon("badge-check", nameRow, 15, "Accent", {
        LayoutOrder = 2,
        ImageTransparency = 0.1
    })

    -- one line of facts, no fake live counters: the invite api is the only way
    -- those numbers would be true and this card does not call it
    local dot = Color3.fromRGB(95, 211, 122)
    local statsDot = mk("Frame", {
        Parent = card,
        Position = UDim2.new(0, PAD, 0, 182),
        Size = UDim2.new(0, 7, 0, 7),
        BackgroundColor3 = dot,
        BorderSizePixel = 0
    })
    mk("UICorner", {Parent = statsDot, CornerRadius = UDim.new(0, 4)})
    local statsLbl = mk("TextLabel", {
        Parent = card,
        Position = UDim2.new(0, PAD + 14, 0, 178),
        Size = UDim2.new(1, -PAD * 2 - 14, 0, 16),
        BackgroundTransparency = 1,
        RichText = false,
        Text = "Made by Ren   |   Free to run",
        Font = Enum.Font.GothamMedium,
        TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Left
    })
    Theme:Register(statsLbl, "TextColor3", "SubText")

    local bodyLbl = mk("TextLabel", {
        Parent = card,
        Position = UDim2.new(0, PAD, 0, 202),
        Size = UDim2.new(1, -PAD * 2, 0, 66),
        BackgroundTransparency = 1,
        Text = "FinWare Hub is a multi-game helper built and maintained by one person. Want a game supported or something fixed? Request it in the Discord - updates and fixes land there first.",
        Font = Enum.Font.GothamMedium,
        TextSize = 13,
        TextWrapped = true,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top
    })
    Theme:Register(bodyLbl, "TextColor3", "SubText")

    -- hairline keeps the button from floating in the paragraph above it
    Theme:Register(mk("Frame", {
        Parent = card,
        Position = UDim2.new(0, PAD, 0, CARD_H - 68),
        Size = UDim2.new(1, -PAD * 2, 0, 1),
        BackgroundColor3 = Theme.Themes.Default.Border,
        BorderSizePixel = 0,
        BackgroundTransparency = 0.65
    }), "BackgroundColor3", "Border")

    local joinBtn = mk("TextButton", {
        Parent = card,
        Position = UDim2.new(0, PAD, 0, CARD_H - 56),
        Size = UDim2.new(1, -PAD * 2, 0, 36),
        BackgroundColor3 = Theme.Themes.Default.Accent,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false
    })
    Theme:Register(joinBtn, "BackgroundColor3", "Accent")
    mk("UICorner", {Parent = joinBtn, CornerRadius = UDim.new(0, 9)})
    local joinRow = mk("Frame", {
        Parent = joinBtn,
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1
    })
    mk("UIListLayout", {
        Parent = joinRow,
        FillDirection = Enum.FillDirection.Horizontal,
        VerticalAlignment = Enum.VerticalAlignment.Center,
        HorizontalAlignment = Enum.HorizontalAlignment.Center,
        Padding = UDim.new(0, 8)
    })
    local joinIcon = mkIcon("discord", joinRow, 14, "Background", {
        LayoutOrder = 1,
        ImageTransparency = 0.05
    })
    local joinLbl = mk("TextLabel", {
        Parent = joinRow,
        Size = UDim2.new(0, 0, 1, 0),
        AutomaticSize = Enum.AutomaticSize.X,
        BackgroundTransparency = 1,
        Text = "Join the Discord",
        Font = Enum.Font.GothamBold,
        TextSize = 13,
        TextXAlignment = Enum.TextXAlignment.Left,
        LayoutOrder = 2
    })
    Theme:Register(joinLbl, "TextColor3", "Background")

    local function close()
        if closed then return end
        closed = true
        for _, c in ipairs(owned) do
            pcall(function() c:Disconnect() end)
        end
        table.clear(owned)
        tween(overlay, {BackgroundTransparency = 1}, 0.18)
        tween(card, {
            GroupTransparency = 1,
            Position = UDim2.new(0.5, 0, 0.5, 10)
        }, 0.18, Enum.EasingStyle.Quad)
        tween(cardStroke, {Transparency = 1}, 0.18)
        task.delay(0.22, function()
            if overlay and overlay.Parent then overlay:Destroy() end
        end)
    end

    -- bounds check instead of trusting which gui ate the click: a press on the
    -- card body must not dismiss it, only a press outside
    ctrack(overlay.InputBegan:Connect(function(input)
        local t = input.UserInputType
        if t ~= Enum.UserInputType.MouseButton1 and t ~= Enum.UserInputType.Touch then return end
        local pos = input.Position
        local cp, cs = card.AbsolutePosition, card.AbsoluteSize
        if pos.X >= cp.X and pos.X <= cp.X + cs.X
            and pos.Y >= cp.Y and pos.Y <= cp.Y + cs.Y then
            return
        end
        close()
    end))
    ctrack(UserInputService.InputBegan:Connect(function(input, sunk)
        if sunk then return end
        if input.KeyCode == Enum.KeyCode.Escape then close() end
    end))
    ctrack(closeBtn.MouseEnter:Connect(function()
        tween(closeBtn, {BackgroundTransparency = 0.4}, 0.14)
        if closeGlyph then tween(closeGlyph, {ImageTransparency = 0}, 0.14) end
    end))
    ctrack(closeBtn.MouseLeave:Connect(function()
        tween(closeBtn, {BackgroundTransparency = 1}, 0.14)
        if closeGlyph then tween(closeGlyph, {ImageTransparency = 0.15}, 0.14) end
    end))
    ctrack(closeBtn.MouseButton1Click:Connect(close))

    -- accent buttons in the lib lerp their own accent for hover and click
    local joinBase = Theme.Themes.Default.Accent
    local joinHover = joinBase:Lerp(Color3.new(1, 1, 1), 0.15)
    local joinClick = joinBase:Lerp(Color3.new(0, 0, 0), 0.15)
    ctrack(joinBtn.MouseEnter:Connect(function()
        tween(joinBtn, {BackgroundColor3 = joinHover}, 0.2)
    end))
    ctrack(joinBtn.MouseLeave:Connect(function()
        tween(joinBtn, {BackgroundColor3 = joinBase}, 0.2)
    end))
    ctrack(joinBtn.MouseButton1Down:Connect(function()
        tween(joinBtn, {BackgroundColor3 = joinClick}, 0.1)
    end))
    ctrack(joinBtn.MouseButton1Up:Connect(function()
        tween(joinBtn, {BackgroundColor3 = joinHover}, 0.1)
    end))
    -- the card stays put: the button reports what the executor could actually do
    -- and holds that answer long enough to read before it resets
    local baseLabel = joinLbl.Text
    local joinBusy = false
    ctrack(joinBtn.MouseButton1Click:Connect(function()
        if joinBusy then return end
        joinBusy = true
        local result = openExternalLink(link)
        if result == "browser" then
            joinLbl.Text = "Opening Discord..."
        elseif result == "clip" then
            joinLbl.Text = "Invite copied"
            if joinIcon then joinIcon.Image = ICONS["check"] end
        else
            joinLbl.Text = "Invite: 3HW9dKgsZy"
        end
        task.delay(2, function()
            if not joinLbl.Parent then return end
            joinLbl.Text = baseLabel
            if joinIcon then joinIcon.Image = ICONS["discord"] end
            joinBusy = false
        end)
    end))

    -- fade and lift in one beat, no bounce: the card is a notice, not an event
    tween(overlay, {BackgroundTransparency = 0.55}, 0.24, Enum.EasingStyle.Quad)
    tween(cardStroke, {Transparency = 0.5}, 0.28)
    tween(card, {
        GroupTransparency = 0,
        Position = UDim2.new(0.5, 0, 0.5, 0)
    }, 0.3, Enum.EasingStyle.Quint)
end

function Library:ResetAll()
    for name, def in pairs(flagDefs) do
        -- element isnt built yet, just remember the default for when it is
        flagValues[name] = def.Default
        applyFlagObjects(name, def.Default, true)
    end
end

-- so re-executing doesnt stack guis
_G.__RUI_Cleanup = function() -- cleanup for next exec
    if Library and Library.Unload then
        Library:Unload()
    end
end

-- hand the header clock an expiry in unix seconds (0 = lifetime key, nil =
-- nothing handed over). millisecond stamps are accepted too and folded to
-- seconds. open windows pick it up on the next tick; a single window can also
-- be set with window:SetKeyTime(exp). the loader sets
-- getgenv().FinWareKeyExpiry and every window reads that as well, so a key
-- system does not have to touch this
function Library:SetKeyTime(expires)
    local n = tonumber(expires)
    if n and n > 1e12 then n = math.floor(n / 1000) end
    self.KeyExpires = n
    if self.Windows then
        for _, w in ipairs(self.Windows) do
            if type(w) == "table" and type(w.SetKeyTime) == "function" then
                w:SetKeyTime(n)
            end
        end
    end
end

-- asset preload for the loading intro: runs once, later windows open
-- straight away since the cache is already warm
local assetsPreloaded = false
local function preloadList()
    local out, seen = {}, {}
    local function add(id)
        if type(id) == "string" and id ~= "" and not seen[id] then
            seen[id] = true
            table.insert(out, id)
        end
    end
    add("rbxassetid://135129405125661") -- FinWare.F first: the loading mark must land before the veil does
    for _, id in pairs(ICONS) do add(id) end
    add(FINWARE_LOGO)
    add(FINWARE_HUB_BANNER)
    add("rbxassetid://13192868549") -- addShadow plate
    return out
end

function Library:CreateWindow(options)
    options = options or {}
    -- Unload sets this so repeated unloads no-op. a fresh window means a fresh
    -- session, so flip it back here instead of leaving auto-load dead
    self.Unloaded = false
    local title = options.Title or "RUI"

    -- every script that loads the lib gets its own config folder, so two
    -- scripts do not overwrite each other's saved setups. explicit wins, then
    -- the env var, then the calling script. the window title is not part of
    -- this: it is display text and two scripts can share it. nothing
    -- detectable leaves the shared RUI/Configs alone
    if options.ConfigScope ~= nil then
        configScopeLocked = true
        applyConfigScope(options.ConfigScope)
    elseif not configScopeLocked then
        local genv = getgenv and getgenv() or nil
        local forced = nil
        if genv and type(genv.RUI_CONFIG_SCOPE) == "string" and genv.RUI_CONFIG_SCOPE ~= "" then
            forced = genv.RUI_CONFIG_SCOPE
        end
        if forced then
            configScopeLocked = true
            applyConfigScope(forced)
        else
            -- getcallingscript first, chunk name second. the identity keeps
            -- two same-named scripts out of one folder via owner.json
            local id, nm = scriptIdentity()
            local srcName, srcRaw = chunkScope()
            local guess = cleanScopeName(nm or srcName or "")
            local identity = id or (srcRaw and ("chunk|" .. srcRaw)) or nil
            if guess then
                -- claimScope returns nil when a dozen ids already hold the
                -- name, same outcome as no name at all: the shared folder
                applyConfigScope(claimScope(guess, identity))
            else
                applyConfigScope(nil)
                warnNoScope()
            end
        end
    end


    -- set while the key gate is up so the window keybind/escape stop working
    local gateActive = false

    -- viewport wasnt ready up top so check again lol
    local curViewport = (Workspace.CurrentCamera and Workspace.CurrentCamera.ViewportSize) or Vector2.new(1920, 1080)
    -- the gui ignores the topbar inset, so draggable/resizable things
    -- reserve the topbar strip themselves instead of the engine doing it
    local TOPBAR = 40
    local curIsMobile = isTouch and not isConsole
    local curIsPhone = curIsMobile and (math.min(curViewport.X, curViewport.Y) < 700)
    local curIsTablet = curIsMobile and not curIsPhone

    local size = options.Size or (curIsPhone and UDim2.new(0, 400, 0, 300))
                                  or (curIsTablet and UDim2.new(0, 550, 0, 350)
                                  or UDim2.new(0, 600, 0, 400))

    -- fab gets made later but the close btn uses it so declare up here
    local fab = nil
    local fabStoredPos = UDim2.new(0, 0, 0.5, 0) -- left middle
    -- lerp state, kept here so the reset button can re-sync it too
    local fabTargetPos, fabCurrentPos = fabStoredPos, fabStoredPos
    -- shared with the drag handlers so "Lock Window" can actually stop dragging
    local lockState = { on = false }

    -- FAB position lives in RUI/fab.cfg and survives sessions, clamped so a
    -- spot saved on another screen size cant strand it off-screen
    local FAB_POS_FILE = "RUI/fab.cfg"
    local FAB_W, FAB_H = 48, 48
    local function loadFabPos()
        local data = readJson(FAB_POS_FILE)
        if type(data) ~= "table" then return nil end
        local xs, xo, ys, yo = tonumber(data.XScale), tonumber(data.XOffset), tonumber(data.YScale), tonumber(data.YOffset)
        if not (xs and xo and ys and yo) then return nil end
        local vp = (Workspace.CurrentCamera and Workspace.CurrentCamera.ViewportSize) or Vector2.new(1920, 1080)
        local x = math.clamp(xs * vp.X + xo, 0, math.max(0, vp.X - FAB_W))
        local y = math.clamp(ys * vp.Y + yo, TOPBAR + FAB_H / 2, math.max(TOPBAR + FAB_H / 2, vp.Y - FAB_H / 2))
        return UDim2.new(0, math.floor(x), 0, math.floor(y))
    end
    local function saveFabPos(pos)
        writeJson(FAB_POS_FILE, { XScale = pos.X.Scale, XOffset = pos.X.Offset, YScale = pos.Y.Scale, YOffset = pos.Y.Offset })
    end

    local gui = mk("ScreenGui", {
        Name = "RUI",
        Parent = GetHui(),
        ResetOnSpawn = false,
        -- full screen: y=0 is the true top. the topbar region is now
        -- usable, so every clamp below reserves TOPBAR itself
        IgnoreGuiInset = true,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling
    })
    ProtectGui(gui)
    track(gui)
    bringToFront(gui)

    notifs:Init(GetHui())

    -- active swallows clicks so they dont reach the game behind the window
    local canvasGroup = mk("CanvasGroup", {
        Parent = gui,
        Size = UDim2.new(0, math.min(340, size.X.Offset), 0, 144), -- loading card first, expands when assets land
        Position = UDim2.new(0.5, 0, 0.5, 0),
        AnchorPoint = Vector2.new(0.5, 0.5),
        ClipsDescendants = true,
        GroupTransparency = 1,
        Active = true
    })
    Theme:Register(canvasGroup, "BackgroundColor3", "Background")
    mk("UICorner", { Parent = canvasGroup, CornerRadius = UDim.new(0, 12) })
    local stroke = mk("UIStroke", { Parent = canvasGroup, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.5 })
    Theme:Register(stroke, "Color", "Border")

    -- clicking anywhere in the window pops it above the other ones
    track(canvasGroup.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            bringToFront(gui)
        end
    end))

    -- canvas clips stuff so shadow has to live on its own frame next to it
    local shadowFrame = mk("Frame", {
        Parent = gui,
        Size = size,
        Position = UDim2.new(0.5, 0, 0.5, 0),
        AnchorPoint = Vector2.new(0.5, 0.5),
        BackgroundTransparency = 1,
        Visible = false
    })
    -- the pop-in lands on the saved opacity. hardcoding 0.1 here left the
    -- window at the 90% default while the slider showed the value it read,
    -- so a re-execute with 100% saved looked untouched
    addShadow(shadowFrame, 0.4 + 0.6 * savedUi.Opacity, 25)

    -- pop-in lands on the saved opacity first so the loading strip is
    -- readable; the expand waits for the asset preload below
    tween(canvasGroup, {GroupTransparency = savedUi.Opacity}, 0.25, Enum.EasingStyle.Quad)

    -- loading veil over the whole card while assets preload: header stays
    -- hidden behind it, and the window expands only when the cache is warm,
    -- so crossing tabs later never waits on an icon or image resolving. mac
    -- boot style: centered mark, wordmark, one thin accent pill, status under it
    local loadVeil = mk("CanvasGroup", {
        Parent = canvasGroup,
        Position = UDim2.new(0, 0, 0, 0),
        Size = UDim2.new(1, 0, 1, 0),
        BorderSizePixel = 0,
        Active = true,
        ZIndex = 200
    })
    Theme:Register(loadVeil, "BackgroundColor3", "Background")
    local loadMark = mk("ImageLabel", {
        Parent = loadVeil,
        AnchorPoint = Vector2.new(0.5, 0),
        Position = UDim2.new(0.5, 0, 0, 16),
        Size = UDim2.new(0, 48, 0, 48),
        BackgroundTransparency = 1,
        Image = "rbxassetid://135129405125661", -- FinWare.F mark
        ScaleType = Enum.ScaleType.Fit,
        ZIndex = 201
    })
    mk("UICorner", {Parent = loadMark, CornerRadius = UDim.new(0, 13)})
    local loadTitle = mk("TextLabel", {
        Parent = loadVeil,
        AnchorPoint = Vector2.new(0.5, 0),
        Position = UDim2.new(0.5, 0, 0, 72),
        Size = UDim2.new(0, 300, 0, 20),
        BackgroundTransparency = 1,
        Text = "FinWare",
        Font = Enum.Font.GothamBold,
        TextSize = 16,
        TextXAlignment = Enum.TextXAlignment.Center,
        ZIndex = 201
    })
    Theme:Register(loadTitle, "TextColor3", "Text")
    local loadTrack = mk("Frame", {
        Parent = loadVeil,
        AnchorPoint = Vector2.new(0.5, 0),
        Position = UDim2.new(0.5, 0, 0, 100),
        Size = UDim2.new(0, 220, 0, 6),
        BorderSizePixel = 0,
        ZIndex = 201
    })
    Theme:Register(loadTrack, "BackgroundColor3", "Section")
    mk("UICorner", {Parent = loadTrack, CornerRadius = UDim.new(1, 0)})
    local loadFill = mk("Frame", {
        Parent = loadTrack,
        Size = UDim2.new(0, 0, 1, 0),
        BorderSizePixel = 0,
        ZIndex = 202
    })
    Theme:Register(loadFill, "BackgroundColor3", "Accent")
    mk("UICorner", {Parent = loadFill, CornerRadius = UDim.new(1, 0)})
    local loadStatus = mk("TextLabel", {
        Parent = loadVeil,
        AnchorPoint = Vector2.new(0.5, 0),
        Position = UDim2.new(0.5, 0, 0, 114),
        Size = UDim2.new(0, 300, 0, 14),
        BackgroundTransparency = 1,
        Text = "Loading assets...",
        Font = Enum.Font.GothamMedium,
        TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Center,
        ZIndex = 201
    })
    Theme:Register(loadStatus, "TextColor3", "SubText")
    track(loadVeil)

    local introDone = false
    local introTargetSize = nil
    local dragBar = nil
    local function finishLoading()
        if not canvasGroup or not canvasGroup.Parent then return end
        tween(loadFill, {Size = UDim2.new(1, 0, 1, 0)}, 0.2, Enum.EasingStyle.Quad)
        tween(loadStatus, {TextTransparency = 1}, 0.12, Enum.EasingStyle.Quad)
        task.wait(0.13)
        if not canvasGroup.Parent then return end
        loadStatus.Text = "Finishing up..."
        tween(loadStatus, {TextTransparency = 0}, 0.12, Enum.EasingStyle.Quad)
        task.wait(0.2)
        if not canvasGroup.Parent then return end
        introDone = true
        -- veil fades out over the expand instead of cutting away. the pill
        -- only appears now, under the growing window
        if dragBar and dragBar.Parent then
            dragBar.Visible = true
        end
        if shadowFrame and shadowFrame.Parent then
            shadowFrame.Visible = true
            local sh = shadowFrame:FindFirstChild("Shadow")
            if sh then
                sh.ImageTransparency = 1
                tween(sh, {ImageTransparency = 0.4 + 0.6 * savedUi.Opacity}, 0.3, Enum.EasingStyle.Quad)
            end
        end
        tween(canvasGroup, {Size = introTargetSize or size}, 0.55, Enum.EasingStyle.Quint)
        tween(loadVeil, {GroupTransparency = 1}, 0.3, Enum.EasingStyle.Quad)
        task.delay(0.32, function()
            if loadVeil and loadVeil.Parent then loadVeil:Destroy() end
        end)
    end

    if assetsPreloaded then
        task.spawn(function()
            task.wait(0.35)
            finishLoading()
        end)
    else
        assetsPreloaded = true
        task.spawn(function()
            local list = preloadList()
            local total = math.max(1, #list)
            local loaded = 0
            local startedAt = os.clock()
            local doneFlag = false
            -- bar catches up smoothly instead of staircasing per asset
            local shown = 0
            task.spawn(function()
                while loadFill.Parent do
                    local target = math.clamp(loaded / total, 0, 1)
                    if math.abs(target - shown) > 0.001 then
                        shown += (target - shown) * 0.18
                    else
                        shown = target
                    end
                    loadFill.Size = UDim2.new(shown, 0, 1, 0)
                    task.wait()
                end
            end)
            task.spawn(function()
                pcall(function()
                    ContentProvider:PreloadAsync(list, function()
                        loaded += 1
                    end)
                end)
                doneFlag = true
            end)
            -- a hung asset must not hold the window hostage; anything still
            -- resolving keeps going in the background
            local deadline = startedAt + 10
            while not doneFlag and os.clock() < deadline do
                task.wait(0.1)
            end
            -- keep the strip up long enough to read as a load, not a flash
            local minWait = startedAt + 0.9
            if os.clock() < minWait then task.wait(minWait - os.clock()) end
            finishLoading()
        end)
    end

    -- keep shadow glued to the window
    track(canvasGroup:GetPropertyChangedSignal("Position"):Connect(function()
        if shadowFrame and shadowFrame.Parent then
            shadowFrame.Position = canvasGroup.Position
        end
    end))
    track(canvasGroup:GetPropertyChangedSignal("Size"):Connect(function()
        if shadowFrame and shadowFrame.Parent then
            shadowFrame.Size = canvasGroup.Size
        end
    end))
    
    if isMobile then
        track(UserInputService:GetPropertyChangedSignal("OnScreenKeyboardVisible"):Connect(function()
            if UserInputService.OnScreenKeyboardVisible then
                local kbSize = UserInputService.OnScreenKeyboardSize
                local yOffset = kbSize.Y > 0 and -(kbSize.Y / 2.5) or -100
                tween(canvasGroup, {Position = UDim2.new(0.5, 0, 0.5, yOffset)}, 0.3, Enum.EasingStyle.Quint)
            else
                tween(canvasGroup, {Position = UDim2.new(0.5, 0, 0.5, 0)}, 0.3, Enum.EasingStyle.Quint)
            end
        end))
    end
    
    local dragBarGui = mk("ScreenGui", {
        Name = "DragBarGui",
        Parent = GetHui(),
        ResetOnSpawn = false,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
        IgnoreGuiInset = true,
        DisplayOrder = RUI_ORDER_BASE + 4000
    })
    track(dragBarGui)

    dragBar = mk("TextButton", {
        Name = "BottomDragBar",
        Parent = dragBarGui,
        Size = UDim2.new(0, 120, 0, 24),
        AnchorPoint = Vector2.new(0.5, 0),
        Position = UDim2.new(0.5, 0, 0.5, 270),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        Visible = true
    })
    dragBar.Visible = false -- shown by finishLoading, pill under the loading card reads broken

    local dragBarVisual = mk("Frame", {
        Name = "Visual",
        Parent = dragBar,
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0.5, -10),
        Size = UDim2.new(0, 100, 0, 4),
        BackgroundColor3 = Theme.Themes.Default.Accent,
        BackgroundTransparency = 0.35,
        BorderSizePixel = 0
    })
    mk("UICorner", {Parent = dragBarVisual, CornerRadius = UDim.new(1, 0)})
    Theme:Register(dragBarVisual, "BackgroundColor3", "Accent")

    local smoothX = dragBar.Position.X.Offset
    local smoothY = dragBar.Position.Y.Offset
    local snapped = false

    -- declared first then assigned, otherwise the closure below grabs the global
    -- one and the self-disconnect never fires
    local renderConn
    renderConn = RunService.RenderStepped:Connect(function()
        if not dragBar or not dragBar.Parent then
            if renderConn then renderConn:Disconnect() end
            return
        end
        if dragBar.Visible then
            local canvasAbs = canvasGroup.AbsolutePosition
            local canvasSize = canvasGroup.AbsoluteSize
            local targetX = canvasAbs.X + canvasSize.X/2
            -- keep the hitbox on screen when the window sits near the bottom
            local targetY = math.clamp(canvasAbs.Y + canvasSize.Y + 65, 40, math.max(40, curViewport.Y - 40))

            if not snapped then
                -- first frame: start at the target instead of flying in from 0,0
                smoothX, smoothY = targetX, targetY
                snapped = true
            end
            local snap = 0.6
            if math.abs(targetX - smoothX) < 0.5 and math.abs(targetY - smoothY) < 0.5 then
                smoothX, smoothY = targetX, targetY
            else
                smoothX = smoothX + (targetX - smoothX) * snap
                smoothY = smoothY + (targetY - smoothY) * snap
                dragBar.Position = UDim2.new(0, smoothX, 0, smoothY)
            end
        end
    end)
    track(renderConn)

    local isDraggingBar = false

    track(dragBar.MouseEnter:Connect(function()
        if isDraggingBar then return end
        tween(dragBarVisual, {Size = UDim2.new(0, 120, 0, 4), BackgroundTransparency = 0.15}, 0.2, Enum.EasingStyle.Quint)
    end))

    track(dragBar.MouseLeave:Connect(function()
        if isDraggingBar then return end
        tween(dragBarVisual, {Size = UDim2.new(0, 100, 0, 4), BackgroundTransparency = 0.35}, 0.2, Enum.EasingStyle.Quint)
    end))

    track(dragBar.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            isDraggingBar = true
            tween(dragBarVisual, {Size = UDim2.new(0, 130, 0, 5), BackgroundTransparency = 0}, 0.15, Enum.EasingStyle.Back)
        end
    end))

    track(dragBar.InputEnded:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            isDraggingBar = false
            tween(dragBarVisual, {Size = UDim2.new(0, 100, 0, 4), BackgroundTransparency = 0.35}, 0.2, Enum.EasingStyle.Quint)
        end
    end))

    drag(dragBar, canvasGroup, function() return not lockState.on end)
    
    local topbar = mk("TextButton", {
        Parent = canvasGroup,
        Size = UDim2.new(1, 0, 0, 40),
        BackgroundTransparency = 1,
        Text = "",
        AutoButtonColor = false
    })
    drag(topbar, canvasGroup, function() return not lockState.on end)
    
    local trafficContainer = mk("Frame", {
        Parent = topbar,
        Size = UDim2.new(0, 54, 1, 0),
        Position = UDim2.new(0, 12, 0, 0),
        BackgroundTransparency = 1
    })

    -- mac dots, 18px click area with a 12px dot
    local function makeTrafficLight(parent, color, visualX, tip)
        local hitbox = mk("TextButton", {
            Parent = parent,
            Size = UDim2.new(0, 18, 0, 18),
            Position = UDim2.new(0, visualX - 3, 0.5, -9),
            BackgroundTransparency = 1,
            Text = "",
            AutoButtonColor = false
        })
        local visual = mk("Frame", {
            Parent = hitbox,
            Size = UDim2.new(0, 12, 0, 12),
            Position = UDim2.new(0.5, -6, 0.5, -6),
            BackgroundColor3 = color
        })
        mk("UICorner", {Parent = visual, CornerRadius = UDim.new(1, 0)})
        pcall(function() hitbox.ToolTip = tip end)
        return hitbox, visual
    end

    local closeBtn, closeVisual = makeTrafficLight(trafficContainer, Color3.fromRGB(255, 95, 86), 0, "Close UI")
    local minBtn, minVisual = makeTrafficLight(trafficContainer, Color3.fromRGB(255, 189, 46), 20, "Minimize")
    local maxBtn, maxVisual = makeTrafficLight(trafficContainer, Color3.fromRGB(39, 201, 63), 40, "Maximize")

    -- the right side of the header is spoken for (key clock + discord), so the
    -- title stops short of it instead of running underneath
    local HEADER_PAD = 12
    local KEY_CLOCK_W = 88
    local HEADER_DISCORD_W = 88
    local titleLbl = mk("TextLabel", {
        Parent = topbar,
        Size = UDim2.new(1, -(74 + KEY_CLOCK_W + 8 + 24 + 8 + HEADER_DISCORD_W + HEADER_PAD + 8), 1, 0),
        Position = UDim2.new(0, 74, 0, -1),
        BackgroundTransparency = 1,
        Text = title,
        Font = Enum.Font.GothamBold,
        TextSize = 14,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd
    })
    Theme:Register(titleLbl, "TextColor3", "Text")

    -- darken the circle on hover
    local function addTrafficHover(visual, color)
        local h, s, v = color:ToHSV()
        local hoverColor = Color3.fromHSV(h, s, math.clamp(v - 0.2, 0, 1))
        track(visual.Parent.MouseEnter:Connect(function()
            tween(visual, {BackgroundColor3 = hoverColor}, 0.2)
        end))
        track(visual.Parent.MouseLeave:Connect(function()
            tween(visual, {BackgroundColor3 = color}, 0.2)
        end))
    end
    addTrafficHover(closeVisual, Color3.fromRGB(255, 95, 86))
    addTrafficHover(minVisual, Color3.fromRGB(255, 189, 46))
    addTrafficHover(maxVisual, Color3.fromRGB(39, 201, 63))
    
    local windowObj = {
        -- session start, used by the Home uptime stat
        StartClock = os.clock(),
        -- the config folder this window reads and writes. travels with the
        -- window so a shared library instance still keeps scripts apart
        ConfigScope = configScope,
        ConfigFolder = CONFIG_FOLDER,
        Tabs = {},
        CurrentTab = nil,
        CanvasGroup = canvasGroup,
        Minimized = false,
        Hidden = false,
        Maximized = false,
        UserOpacity = savedUi.Opacity,
        DefaultSize = size,
        DefaultPosition = UDim2.new(0.5, 0, 0.5, 0),
        DefaultMaximized = false,
        Keybind = Library.ToggleKeybind,
        Locked = false,
        nextOrder = 10,
        switching = false
    }

    -- ---- header right: key clock, then the discord invite ----
    -- the clock shows a real remaining time, not a decorative zero: the loader
    -- writes getgenv().FinWareKeyExpiry from the mint response (keyExpires, unix
    -- seconds, 0 for a lifetime key) and every window reads it once a second.
    -- window:SetKeyTime(exp) and RUI:SetKeyTime(exp) still work for a manual
    -- hand-off.
    local DISCORD_INVITE = "https://discord.com/invite/3HW9dKgsZy"

    local keyChip = mk("Frame", {
        Parent = topbar,
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -(HEADER_PAD + HEADER_DISCORD_W + 8), 0.5, 0),
        Size = UDim2.new(0, KEY_CLOCK_W, 0, 24),
        BackgroundColor3 = Theme.Themes.Default.Section,
        BorderSizePixel = 0
    })
    Theme:Register(keyChip, "BackgroundColor3", "Section")
    mk("UICorner", { Parent = keyChip, CornerRadius = UDim.new(0, 7) })
    Theme:Register(mk("UIStroke", {
        Parent = keyChip,
        Thickness = 1,
        Color = Theme.Themes.Default.Border,
        Transparency = 0.5
    }), "Color", "Border")
    local keyRow = mk("Frame", {
        Parent = keyChip,
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1
    })
    mk("UIListLayout", {
        Parent = keyRow,
        FillDirection = Enum.FillDirection.Horizontal,
        VerticalAlignment = Enum.VerticalAlignment.Center,
        HorizontalAlignment = Enum.HorizontalAlignment.Center,
        Padding = UDim.new(0, 5)
    })
    local keyIcon = mkIcon("clock", keyRow, 12, "SubText", {
        LayoutOrder = 1,
        ImageTransparency = 0.15
    })
    local keyLbl = mk("TextLabel", {
        Parent = keyRow,
        Size = UDim2.new(0, 0, 1, 0),
        AutomaticSize = Enum.AutomaticSize.X,
        BackgroundTransparency = 1,
        Text = "00:00:00",
        Font = Enum.Font.GothamMedium,
        TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Left,
        LayoutOrder = 2
    })
    Theme:Register(keyLbl, "TextColor3", "SubText")

    -- a millisecond stamp is 13 digits, a second stamp 10. take either, reject
    -- anything that is not a number so a bad hand-off cannot paint nonsense
    local function normaliseExpiry(v)
        local n = tonumber(v)
        if not n or n ~= n then return nil end
        if n > 1e12 then n = math.floor(n / 1000) end
        return n
    end

    -- window first, then the library, then getgenv().FinWareKeyExpiry which the
    -- loader writes straight off the mint response. nil means nothing was handed
    -- over, 0 means the key service called it a lifetime key
    local function clockExpiry()
        local exp = windowObj.KeyExpires
        if exp == nil then exp = Library.KeyExpires end
        if exp == nil then
            local ok, genvRef = pcall(function()
                return getgenv and getgenv() or _G
            end)
            if ok and type(genvRef) == "table" then
                exp = genvRef.FinWareKeyExpiry
            end
        end
        return normaliseExpiry(exp)
    end

    local function paintClock()
        local exp = clockExpiry()
        local now = os.time()
        local text, col
        if exp == nil then
            text = "00:00:00"
            col = Theme.Themes.Default.SubText
        elseif exp <= 0 then
            -- the key service said this key never expires
            text = "LIFETIME"
            col = Theme.Themes.Default.SubText
        elseif exp <= now then
            text = "EXPIRED"
            col = DANGER
        else
            local left = exp - now
            text = string.format("%02d:%02d:%02d",
                math.floor(left / 3600),
                math.floor((left % 3600) / 60),
                left % 60)
            col = left <= 60 and DANGER or Theme.Themes.Default.SubText
        end
        -- one property write per second is cheap, but a hidden window waking on a
        -- whole-second tick does not need to touch an unchanged label
        if keyLbl.Text ~= text then keyLbl.Text = text end
        keyLbl.TextColor3 = col
        if keyIcon then keyIcon.ImageColor3 = col end
    end

    function windowObj:SetKeyTime(expires)
        windowObj.KeyExpires = normaliseExpiry(expires)
        paintClock()
    end

    -- one second is all the clock needs, heartbeat keeps it cheap and tracked
    local clockAcc = 0
    track(RunService.Heartbeat:Connect(function(dt)
        clockAcc = clockAcc + dt
        if clockAcc < 1 then return end
        clockAcc = 0
        paintClock()
    end))
    paintClock()

    local headerDiscord = mk("TextButton", {
        Parent = topbar,
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -HEADER_PAD, 0.5, 0),
        Size = UDim2.new(0, HEADER_DISCORD_W, 0, 24),
        BackgroundColor3 = Theme.Themes.Default.Section,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false
    })
    Theme:Register(headerDiscord, "BackgroundColor3", "Section")
    mk("UICorner", { Parent = headerDiscord, CornerRadius = UDim.new(0, 7) })
    local headerDiscordStroke = mk("UIStroke", {
        Parent = headerDiscord,
        Thickness = 1,
        Color = Theme.Themes.Default.Border,
        Transparency = 0.5
    })
    Theme:Register(headerDiscordStroke, "Color", "Border")
    local headerDiscordRow = mk("Frame", {
        Parent = headerDiscord,
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1
    })
    mk("UIListLayout", {
        Parent = headerDiscordRow,
        FillDirection = Enum.FillDirection.Horizontal,
        VerticalAlignment = Enum.VerticalAlignment.Center,
        HorizontalAlignment = Enum.HorizontalAlignment.Center,
        Padding = UDim.new(0, 8)
    })
    mkIcon("discord", headerDiscordRow, 12, "Text", {
        LayoutOrder = 1,
        ImageTransparency = 0.15
    })
    local headerDiscordLbl = mk("TextLabel", {
        Parent = headerDiscordRow,
        Size = UDim2.new(0, 52, 1, 0),
        BackgroundTransparency = 1,
        Text = "Discord",
        Font = Enum.Font.GothamMedium,
        TextSize = 12,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
        LayoutOrder = 2
    })
    Theme:Register(headerDiscordLbl, "TextColor3", "Text")
    -- same press feel as the lib buttons: Section -> Hover -> Click, 0.1s down
    track(headerDiscord.MouseEnter:Connect(function()
        tween(headerDiscord, {BackgroundColor3 = Theme.Themes.Default.Hover}, 0.2)
        tween(headerDiscordStroke, {Transparency = 0}, 0.2)
    end))
    track(headerDiscord.MouseLeave:Connect(function()
        tween(headerDiscord, {BackgroundColor3 = Theme.Themes.Default.Section}, 0.2)
        tween(headerDiscordStroke, {Transparency = 0.5}, 0.2)
    end))
    track(headerDiscord.MouseButton1Down:Connect(function()
        tween(headerDiscord, {BackgroundColor3 = Theme.Themes.Default.Click}, 0.1)
    end))
    track(headerDiscord.MouseButton1Up:Connect(function()
        tween(headerDiscord, {BackgroundColor3 = Theme.Themes.Default.Hover}, 0.1)
    end))
    track(headerDiscord.MouseButton1Click:Connect(function()
        Library:DiscordCard(DISCORD_INVITE)
    end))

    -- one place that hides/shows the whole window, the close button, escape, the
    -- keybind and :Toggle all go through here so they cant drift apart.
    -- the FAB is NOT touched here, it stays visible no matter what
    local function setHidden(hidden)
        windowObj.Hidden = hidden
        if hidden then
            tween(canvasGroup, {GroupTransparency = 1}, 0.3)
            tween(stroke, {Transparency = 1}, 0.3)
            local sh = shadowFrame:FindFirstChild("Shadow")
            if sh then tween(sh, {ImageTransparency = 1}, 0.3) end
            dragBar.Visible = false
            task.delay(0.3, function()
                if windowObj.Hidden then
                    canvasGroup.Visible = false
                    shadowFrame.Visible = false
                end
            end)
        else
            canvasGroup.Visible = true
            shadowFrame.Visible = true
            tween(canvasGroup, {GroupTransparency = windowObj.UserOpacity}, 0.3)
            tween(stroke, {Transparency = 0.5}, 0.3)
            local sh = shadowFrame:FindFirstChild("Shadow")
            if sh then tween(sh, {ImageTransparency = 0.4 + 0.6 * windowObj.UserOpacity}, 0.3) end
            if not windowObj.Minimized then
                dragBar.Visible = true
            end
        end
    end

    -- these live up here because the settings tab below wires em up, and a
    -- callback that only runs later still has to see the key exist

    local keyHintChip = nil
    -- the sidebar collapses to zero height when the window is minimized, so the
    -- hint would land on the traffic lights. assigned with the hint itself, used
    -- by minimize, reset and config load so the two never disagree
    local keyHintBox = nil
    local syncMinimizedUi

    function windowObj:SetKeybind(keyCode)
        if keyCode ~= nil and (typeof(keyCode) ~= "EnumItem" or keyCode.EnumType ~= Enum.KeyCode) then
            return
        end
        windowObj.Keybind = keyCode or windowObj.Keybind
        if keyHintChip then
            local valid = typeof(windowObj.Keybind) == "EnumItem" and windowObj.Keybind.EnumType == Enum.KeyCode
            keyHintChip.Text = valid and windowObj.Keybind.Name or "None"
        end
    end

    function windowObj:Lock()
        windowObj.Locked = true
        lockState.on = true
        -- this used to set GroupTransparency = 1, which hid the window and made
        -- Unlock (and the Settings toggle) unreachable. lock freezes the window,
        -- it doesnt remove it
        canvasGroup.GroupTransparency = windowObj.UserOpacity
    end

    function windowObj:Unlock()
        windowObj.Locked = false
        lockState.on = false
        canvasGroup.GroupTransparency = windowObj.UserOpacity
    end

    track(closeBtn.MouseButton1Click:Connect(function()
        if windowObj.Locked then return end
        setHidden(true)
    end))

    -- one function for the minimize state so the titlebar button and the
    -- dynamic island's Restore action drive the same path
    local function setMinimized(v)
        if windowObj.Locked then return end
        v = v and true or false
        if windowObj.Minimized == v then return end
        windowObj.Minimized = v
        if v then
            -- remember the size they had so we can put it back, not the default
            windowObj.PreMinSize = canvasGroup.Size
            tween(canvasGroup, {Size = UDim2.new(0, canvasGroup.Size.X.Offset, 0, 40)}, 0.4, Enum.EasingStyle.Quint)
            dragBar.Visible = false
        else
            tween(canvasGroup, {Size = windowObj.PreMinSize or size}, 0.4, Enum.EasingStyle.Quint)
            dragBar.Visible = true
        end
        syncMinimizedUi()
    end
    windowObj.Minimize = setMinimized
    track(minBtn.MouseButton1Click:Connect(function()
        setMinimized(not windowObj.Minimized)
    end))

    track(maxBtn.MouseButton1Click:Connect(function()
        if windowObj.Locked or windowObj.Minimized then return end
        windowObj.Maximized = not windowObj.Maximized
        if windowObj.Maximized then
            windowObj.PreMaxSize = canvasGroup.Size
            windowObj.PreMaxPosition = canvasGroup.Position
            local maxSize = curIsPhone and UDim2.new(0, 500, 0, 400)
                                or (curIsTablet and UDim2.new(0, 600, 0, 400)
                                or UDim2.new(0, 800, 0, 600))
            tween(canvasGroup, {Size = maxSize, Position = UDim2.new(0.5, 0, 0.5, 0)}, 0.4, Enum.EasingStyle.Quint)
        else
            tween(canvasGroup, {
                Size = windowObj.PreMaxSize or size,
                Position = windowObj.PreMaxPosition or windowObj.DefaultPosition
            }, 0.4, Enum.EasingStyle.Quint)
        end
    end))
    
    local tabContainer
    local tabList
    local tabLayout
    local contentContainer

    tabContainer = mk("Frame", {
        Parent = canvasGroup,
        Size = UDim2.new(0, 150, 1, -40),
        Position = UDim2.new(0, 0, 0, 40),
        BackgroundTransparency = 1
    })

    tabList = mk("ScrollingFrame", {
        Parent = tabContainer,
        Size = UDim2.new(1, 0, 1, -10),
        Position = UDim2.new(0, 0, 0, 0),
        BackgroundTransparency = 1,
        ScrollBarThickness = 0,
        CanvasSize = UDim2.new(0, 0, 0, 0)
    })
    tabLayout = mk("UIListLayout", {
        Parent = tabList,
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 5),
        HorizontalAlignment = Enum.HorizontalAlignment.Center
    })
    mk("UIPadding", {
        Parent = tabList,
        -- the list sits 5px below the header, so the first tab needs the same
        -- top inset or the scrolling frame clips its outline
        PaddingTop = UDim.new(0, 5),
        PaddingBottom = UDim.new(0, 10)
    })

    track(tabLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
        tabList.CanvasSize = UDim2.new(0, 0, 0, tabLayout.AbsoluteContentSize.Y + 15)
    end))

    -- PC-only key hint pinned to the bottom of the sidebar. touch users get
    -- the floating open button instead, so the list keeps its full height.
    if not isMobile then
        tabList.Size = UDim2.new(1, 0, 1, -46)
        local keyHint = mk("Frame", {
            Parent = tabContainer,
            Size = UDim2.new(1, -20, 0, 30),
            Position = UDim2.new(0, 10, 1, -36),
            BackgroundColor3 = Theme.Themes.Default.Section,
            BorderSizePixel = 0
        })
        Theme:Register(keyHint, "BackgroundColor3", "Section")
        mk("UICorner", {Parent = keyHint, CornerRadius = UDim.new(0, 7)})
        mk("UIPadding", {
            Parent = keyHint,
            PaddingLeft = UDim.new(0, 8),
            PaddingRight = UDim.new(0, 8)
        })
        mk("UIListLayout", {
            Parent = keyHint,
            FillDirection = Enum.FillDirection.Horizontal,
            VerticalAlignment = Enum.VerticalAlignment.Center,
            HorizontalAlignment = Enum.HorizontalAlignment.Center,
            Padding = UDim.new(0, 7)
        })
        keyHintBox = keyHint
        windowObj.KeyHintIcon = mkIcon("key-round", keyHint, 12, "SubText", { LayoutOrder = 0, ImageTransparency = 0.1 })
        keyHintChip = mk("TextLabel", {
            Parent = keyHint,
            LayoutOrder = 1,
            Size = UDim2.new(0, 0, 1, 0),
            AutomaticSize = Enum.AutomaticSize.X,
            BackgroundTransparency = 1,
            Text = (typeof(windowObj.Keybind) == "EnumItem" and windowObj.Keybind.EnumType == Enum.KeyCode) and windowObj.Keybind.Name or "None",
            Font = Enum.Font.GothamBold,
            TextSize = 10,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd
        })
        Theme:Register(keyHintChip, "TextColor3", "Text")
        mk("UISizeConstraint", {
            Parent = keyHintChip,
            MaxSize = Vector2.new(60, 30)
        })
        windowObj.KeyHintTail = mk("TextLabel", {
            Parent = keyHint,
            LayoutOrder = 2,
            Size = UDim2.new(0, 0, 1, 0),
            AutomaticSize = Enum.AutomaticSize.X,
            BackgroundTransparency = 1,
            Text = "to toggle",
            Font = Enum.Font.GothamMedium,
            TextSize = 10,
            TextXAlignment = Enum.TextXAlignment.Left
        })
        Theme:Register(windowObj.KeyHintTail, "TextColor3", "SubText")
    end
    -- after the key-hint resize above: tabList is shortened to clear the
    -- chip, so the bottom fade lands on the list edge, not over the chip
    Library._AddEdgeFade(tabList)

    -- collapsed to a 40px bar the two columns still paint (and still take
    -- clicks) past the edge, so the bar keeps only its header
    function syncMinimizedUi()
        local minimized = windowObj.Minimized
        if keyHintBox then keyHintBox.Visible = not minimized end
        if tabContainer then tabContainer.Visible = not minimized end
        if contentContainer then contentContainer.Visible = not minimized end
        -- grip rides the sidebar: gone with it when the window is just
        -- the title strip, back when restored. single source of truth
        if windowObj.SideGrip then windowObj.SideGrip.Visible = not minimized end
    end

    contentContainer = mk("Frame", {
        Parent = canvasGroup,
        Size = UDim2.new(1, -150, 1, -40),
        Position = UDim2.new(0, 150, 0, 40),
        BackgroundTransparency = 1,
        ClipsDescendants = true
    })

    -- sidebar collapse: icon-only rail, state persisted in RUI/ui.cfg.
    -- the handle is a slim grip centered on the sidebar's right edge,
    -- so it never collides with tabs or the header row
    windowObj.TabRefs = {}
    windowObj.SidebarCollapsed = savedUi.Sidebar == true
    local sideHandle = mk("TextButton", {
        Parent = canvasGroup,
        -- centered on the sidebar divider: half in the rail, half over
        -- content, so it never crowds the icon column
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0, 150, 0.5, 0),
        Size = UDim2.new(0, 12, 0, 44),
        BackgroundColor3 = Theme.Themes.Default.Container,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 5
    })
    Theme:Register(sideHandle, "BackgroundColor3", "Container")
    mk("UICorner", {Parent = sideHandle, CornerRadius = UDim.new(1, 0)})
    local sideHandleStroke = mk("UIStroke", {Parent = sideHandle, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.25})
    local sideHandleIcon = mkIcon("chevrons-left", sideHandle, 11, "SubText", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0.5, 0)
    })
    -- quiet grip: brightens on hover so it reads as interactive without
    -- shouting on top of the content behind it
    track(sideHandle.MouseEnter:Connect(function()
        tween(sideHandle, {BackgroundColor3 = Theme.Themes.Default.Hover}, 0.15)
        tween(sideHandleStroke, {Color = Theme.Themes.Default.Accent, Transparency = 0.5}, 0.15)
        tween(sideHandleIcon, {ImageColor3 = Theme.Themes.Default.Accent, ImageTransparency = 0}, 0.15)
    end))
    track(sideHandle.MouseLeave:Connect(function()
        tween(sideHandle, {BackgroundColor3 = Theme.Themes.Default.Container}, 0.15)
        tween(sideHandleStroke, {Color = Theme.Themes.Default.Border, Transparency = 0.25}, 0.15)
        tween(sideHandleIcon, {ImageColor3 = Theme.Themes.Default.SubText, ImageTransparency = 0.1}, 0.15)
    end))
    local function styleTabRef(ref)
        local collapsed = windowObj.SidebarCollapsed
        -- no button-width tween: the button is (1,-20) inside the rail, so
        -- its width already follows the container smoothly. padding alone
        -- recenters the icon (row is 32 wide collapsed, icon 14, so 9px)
        tween(ref.Label, {TextTransparency = collapsed and 1 or 0}, 0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        tween(ref.Pad, {
            PaddingLeft = UDim.new(0, collapsed and 9 or 14),
            PaddingRight = UDim.new(0, collapsed and 9 or 8)
        }, 0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        -- icon-only rail gets a circular active highlight, expanded keeps
        -- the soft rounded square
        if ref.Corner then
            tween(ref.Corner, {CornerRadius = collapsed and UDim.new(1, 0) or UDim.new(0, 8)}, 0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        end
    end
    -- icon-only rail has the width budget for two columns of section cards.
    -- deterministic: sections are reparented into two auto-height columns
    -- (odd -> left, even -> right) instead of relying on UIListLayout wrap,
    -- which would not pair them when other full-width children interleave
    windowObj.ApplyContentGrid = function(t)
        local collapsed = windowObj.SidebarCollapsed
        if not (t.GridFrame and t.GridCols) then return end
        t.GridFrame.Visible = collapsed
        -- the accent separators belong to the single-column flow; in the
        -- two-column grid they would cut across both cards
        for _, sep in ipairs(t.Separators or {}) do
            if sep.Parent then sep.Visible = not collapsed end
        end
        for i, ref in ipairs(t.SectionRefs or {}) do
            local fr = ref.Frame
            if fr and fr.Parent then
                local h = fr.Size.Y.Offset
                if collapsed then
                    fr.Parent = t.GridCols[(i % 2 == 1) and 1 or 2]
                    fr.LayoutOrder = ref.Order
                    tween(fr, {Size = UDim2.new(1, 0, 0, h)}, 0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
                else
                    fr.Parent = t.ContentScroll
                    fr.LayoutOrder = ref.Order
                    tween(fr, {Size = UDim2.new(1, -20, 0, h)}, 0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
                end
            end
        end
    end
    local function applySidebarState()
        local collapsed = windowObj.SidebarCollapsed
        tween(tabContainer, {Size = UDim2.new(0, collapsed and 52 or 150, 1, -40)}, 0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        tween(contentContainer, {
            Size = UDim2.new(1, collapsed and -52 or -150, 1, -40),
            Position = UDim2.new(0, collapsed and 52 or 150, 0, 40)
        }, 0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        tween(sideHandle, {Position = UDim2.new(0, collapsed and 52 or 150, 0.5, 0)}, 0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        -- flip the glyph at the midpoint so it changes while the rail is
        -- moving, not before it starts
        local wantIcon = Library:GetIcon(collapsed and "chevrons-right" or "chevrons-left")
        task.delay(0.11, function()
            if wantIcon and sideHandle.Parent then sideHandleIcon.Image = wantIcon end
        end)
        -- icon-only rail: keep the key glyph, drop the text that will not
        -- fit in 52px. expanded goes back to the full chip
        if keyHintBox then
            if windowObj.KeyHintIcon then windowObj.KeyHintIcon.Visible = collapsed end
            keyHintChip.Visible = not collapsed
            if windowObj.KeyHintTail then windowObj.KeyHintTail.Visible = not collapsed end
        end
    end
    track(sideHandle.MouseButton1Click:Connect(function()
        windowObj.SidebarCollapsed = not windowObj.SidebarCollapsed
        savedUi.Sidebar = windowObj.SidebarCollapsed
        queueUiStateSave()
        applySidebarState()
        for _, ref in ipairs(windowObj.TabRefs) do
            styleTabRef(ref)
        end
        for _, t in ipairs(windowObj.Tabs) do
            windowObj.ApplyContentGrid(t)
        end
    end))
    windowObj.ApplySidebarState = applySidebarState
    windowObj.StyleTabRef = styleTabRef
    windowObj.SideGrip = sideHandle
    sideHandle.Visible = not windowObj.Minimized
    applySidebarState()

    -- where tabs show up
    local contentArea = mk("Frame", {
        Parent = contentContainer,
        Size = UDim2.new(1, 0, 1, -10),
        Position = UDim2.new(0, 0, 0, 5),
        BackgroundTransparency = 1,
        ClipsDescendants = true
    })

    -- stash for hidden tabs so layout doesnt break
    local hiddenContainer = mk("CanvasGroup", {
        Parent = contentContainer,
        Size = UDim2.new(1, 0, 1, -10),
        Position = UDim2.new(0, 0, 0, 5),
        BackgroundTransparency = 1,
        GroupTransparency = 1,
        Visible = true
    })
    
    -- little floating open btn. built everywhere now, hidden by default
    -- on desktop (the keybind covers it) so the island's Show FAB can
    -- reveal it on PC too
    do
        local fabWidth = FAB_W
        local fabHeight = FAB_H

        -- resume from wherever they left it last session
        local savedFab = loadFabPos()
        if savedFab then
            fabStoredPos = savedFab
        end

        fab = mk("ImageButton", {
            Parent = gui,
            Size = UDim2.new(0, fabWidth, 0, fabHeight),
            Position = fabStoredPos,
            AnchorPoint = Vector2.new(0, 0.5),
            Image = "rbxassetid://103866974683905",
            ScaleType = Enum.ScaleType.Fit,
            ImageTransparency = windowObj.UserOpacity,
            AutoButtonColor = false,
            -- touch devices see it by default; desktop starts hidden
            Visible = isMobile,
            ClipsDescendants = false,
            BackgroundTransparency = windowObj.UserOpacity
        })
        -- rounded square
        mk("UICorner", {Parent = fab, CornerRadius = UDim.new(0, 14)})
        -- exposed so the island can toggle it without reaching into scope
        windowObj.Fab = fab

        -- outline, softened so the glyph does the shouting
        local fabStroke = mk("UIStroke", {
            Parent = fab,
            Thickness = 1,
            Color = Theme.Themes.Default.Accent,
            Transparency = 0.45
        })
        Theme:Register(fabStroke, "Color", "Accent")

        -- same bg as the window
        Theme:Register(fab, "BackgroundColor3", "Background")

        addShadow(fab, 0.3, 14)

        -- drag vs tap tracking
        local fabDragging = false
        local fabDragMoved = false
        local fabStartInputPos = nil
        local fabStartObjPos = nil
        fabTargetPos = fabStoredPos
        fabCurrentPos = fabStoredPos
        local dragInput = nil
        local DRAG_THRESHOLD = 5

        -- smooth follow while dragging
        track(RunService.RenderStepped:Connect(function()
            if not fab or not fab.Parent then return end
            if fabDragging and fabDragMoved then
                local alpha = 0.35
                fabCurrentPos = UDim2.new(
                    fabCurrentPos.X.Scale,
                    fabCurrentPos.X.Offset + (fabTargetPos.X.Offset - fabCurrentPos.X.Offset) * alpha,
                    fabCurrentPos.Y.Scale,
                    fabCurrentPos.Y.Offset + (fabTargetPos.Y.Offset - fabCurrentPos.Y.Offset) * alpha
                )
                fab.Position = fabCurrentPos
            end
        end))

        -- press down
        track(fab.InputBegan:Connect(function(input)
            if input.UserInputType == Enum.UserInputType.MouseButton1
               or input.UserInputType == Enum.UserInputType.Touch then
                fabDragging = true
                fabDragMoved = false
                dragInput = input
                fabStartInputPos = input.Position
                -- snap to wherever the lerp is headed so starting a drag
                -- mid-animation doesnt pull it backwards
                fab.Position = fabTargetPos
                fabStartObjPos = fabTargetPos
                fabCurrentPos = fabTargetPos
                -- little press-in
                tween(fab, {Size = UDim2.new(0, fabWidth - 4, 0, fabHeight - 4)}, 0.08, Enum.EasingStyle.Quad)
            end
        end))

        -- track finger even if it slides off the btn
        track(UserInputService.InputChanged:Connect(function(input, processed)
            if fabDragging and input == dragInput and (input.UserInputType == Enum.UserInputType.MouseMovement
               or input.UserInputType == Enum.UserInputType.Touch) then
                if fabStartInputPos and (input.Position - fabStartInputPos).Magnitude > DRAG_THRESHOLD then
                    fabDragMoved = true
                end
                if fabDragMoved and fabStartObjPos then
                    local delta = input.Position - fabStartInputPos
                    fabTargetPos = UDim2.new(
                        fabStartObjPos.X.Scale, fabStartObjPos.X.Offset + delta.X,
                        fabStartObjPos.Y.Scale, fabStartObjPos.Y.Offset + delta.Y
                    )
                end
            end
        end))

        -- release (works even off the btn)
        track(UserInputService.InputEnded:Connect(function(input, processed)
            if fabDragging and input == dragInput then
                local wasDrag = fabDragMoved
                fabDragging = false
                dragInput = nil
                fabStartInputPos = nil
                fabStartObjPos = nil
                -- pop back
                tween(fab, {Size = UDim2.new(0, fabWidth, 0, fabHeight)}, 0.2, Enum.EasingStyle.Back)
                if not wasDrag then
                    -- tapped, toggle ui same as the keybind (locked = no hiding)
                    if windowObj.Locked and not windowObj.Hidden then return end
                    setHidden(not windowObj.Hidden)
                else
                    -- dragged, save where it rests (the lerp target, not the
                    -- lagging render position) so sessions resume in place
                    fabStoredPos = fabTargetPos
                    saveFabPos(fabStoredPos)
                end
            end
        end))
    end
    
    -- resize grip, has to live inside the canvas because canvas clips its children
    if options.Resizable ~= false then
        local grip = mk("TextButton", {
            Parent = canvasGroup,
            Size = UDim2.new(0, 18, 0, 18),
            Position = UDim2.new(1, -18, 1, -18),
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Text = "",
            AutoButtonColor = false
        })
        local gripDot = mk("Frame", {
            Parent = grip,
            Size = UDim2.new(0, 7, 0, 7),
            Position = UDim2.new(1, -5, 1, -5),
            BackgroundColor3 = Theme.Themes.Default.SubText,
            BackgroundTransparency = 0.55,
            BorderSizePixel = 0
        })
        mk("UICorner", {Parent = gripDot, CornerRadius = UDim.new(1, 0)})
        Theme:Register(gripDot, "BackgroundColor3", "SubText")

        local resizing = false
        local grabStart, grabSize

        track(grip.InputBegan:Connect(function(input)
            if windowObj.Maximized or windowObj.Minimized then return end
            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                resizing = true
                grabStart = input.Position
                grabSize = canvasGroup.AbsoluteSize
                tween(gripDot, {BackgroundTransparency = 0}, 0.15)
            end
        end))

        track(UserInputService.InputChanged:Connect(function(input)
            if not resizing then return end
            if input.UserInputType ~= Enum.UserInputType.MouseMovement and input.UserInputType ~= Enum.UserInputType.Touch then return end
            local curViewport = (Workspace.CurrentCamera and Workspace.CurrentCamera.ViewportSize) or Vector2.new(1920, 1080)
            local delta = input.Position - grabStart
            local w = math.clamp(grabSize.X + delta.X, 400, math.max(400, curViewport.X - 20))
            local h = math.clamp(grabSize.Y + delta.Y, 260, math.max(260, curViewport.Y - TOPBAR - 20))
            canvasGroup.Size = UDim2.new(0, w, 0, h)
        end))

        track(UserInputService.InputEnded:Connect(function(input)
            if not resizing then return end
            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                resizing = false
                tween(gripDot, {BackgroundTransparency = 0.55}, 0.2)
            end
        end))
    end

    -- the esc menu consumes keys as "processed", so the toggle keybind is
    -- dead while it is open unless we know the menu is up and let that one
    -- key through. everything else stays gated exactly as before
    local menuOpen = false
    track(GuiService.MenuOpened:Connect(function() menuOpen = true end))
    track(GuiService.MenuClosed:Connect(function() menuOpen = false end))
    track(UserInputService.InputBegan:Connect(function(input, processed)
        if processed and not (menuOpen and input.KeyCode == windowObj.Keybind) then return end
        -- click outside an open dropdown collapses it
        if activeDropdown and (input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch) then
            local frame = activeDropdown.Frame
            if frame and frame.Parent then
                local abs = frame.AbsolutePosition
                local sz = frame.AbsoluteSize
                local h = activeDropdown.Height or sz.Y
                local px, py = input.Position.X, input.Position.Y
                if px < abs.X or px > abs.X + sz.X or py < abs.Y or py > abs.Y + h then
                    pcall(activeDropdown.Close)
                end
            end
        end
        -- escape closes it unless a keybind element is waiting on a key
        if input.KeyCode == Enum.KeyCode.Escape and not windowObj.Locked and not windowObj.Hidden and not listeningKeybind then
            setHidden(true)
            return
        end
        if input.KeyCode == windowObj.Keybind and not listeningKeybind then
            -- search palette owns the screen while open
            if windowObj.SearchOpen then return end
            if windowObj.Locked and not windowObj.Hidden then return end
            setHidden(not windowObj.Hidden)
        end
    end))
    
    function windowObj:CreateTab(name, layoutOrder, customBuild, iconName)
        local tabBtn = mk("TextButton", {
            Parent = tabList,
            Size = UDim2.new(1, -20, 0, 32),
            BackgroundTransparency = 1,
            Text = "",
            AutoButtonColor = false,
            LayoutOrder = layoutOrder or windowObj.nextOrder
        })
        if not layoutOrder then
            windowObj.nextOrder = windowObj.nextOrder + 1
        end

        -- icon and label are real children so they can be laid out properly.
        -- UIPadding never affected the button's own Text, which is why the
        -- old version drew glyphs on top of the first letter
        -- soft container-coloured halo behind the tab, like the hover glow but
    -- held when selected. no outline, no rail
    local tabGlow = mk("ImageLabel", {
        Parent = tabBtn,
        Size = UDim2.new(1, 24, 1, 24),
        Position = UDim2.new(0, -12, 0, -12),
        BackgroundTransparency = 1,
        Image = "rbxassetid://13192868549",
        ImageColor3 = Theme.Themes.Default.Container,
        ImageTransparency = 1,
        ScaleType = Enum.ScaleType.Slice,
        SliceCenter = Rect.new(256, 256, 256, 256),
        ZIndex = 0
    })
    Theme:Register(tabGlow, "ImageColor3", "Container")

    local tabBg = mk("Frame", {
        Parent = tabBtn,
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundColor3 = Theme.Themes.Default.Hover,
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ZIndex = 1
    })
    Theme:Register(tabBg, "BackgroundColor3", "Hover")
    local tabBgCorner = mk("UICorner", {Parent = tabBg, CornerRadius = UDim.new(0, 8)})

    local row = mk("Frame", {
            Parent = tabBtn,
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundTransparency = 1,
            ZIndex = 2
        })
        local rowLayout = mk("UIListLayout", {
            Parent = row,
            SortOrder = Enum.SortOrder.LayoutOrder,
            FillDirection = Enum.FillDirection.Horizontal,
            VerticalAlignment = Enum.VerticalAlignment.Center,
            HorizontalAlignment = Enum.HorizontalAlignment.Left,
            Padding = UDim.new(0, 9)
        })
        local rowPad = mk("UIPadding", {
            Parent = row,
            -- 32px was for the old pill we removed, keep the row tight left
            PaddingLeft = UDim.new(0, 14),
            PaddingRight = UDim.new(0, 8)
        })

        local tabIcon = nil
        if iconName then
            tabIcon = mkIcon(iconName, row, 14, "SubText", {
                LayoutOrder = 1,
                ImageTransparency = 0.1
            })
        end
        local tabLabel = mk("TextLabel", {
            Parent = row,
            Size = UDim2.new(1, tabIcon and -23 or 0, 1, 0),
            BackgroundTransparency = 1,
            Text = name,
            Font = Enum.Font.GothamMedium,
            TextSize = 13,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd,
            LayoutOrder = 2
        })
        Theme:Register(tabLabel, "TextColor3", "SubText")
        mk("UICorner", {Parent = tabBtn, CornerRadius = UDim.new(0, 8)})
        -- registered for the sidebar collapse: it needs the button, the
        -- label, and the row's layout/padding to go icon-only cleanly
        do
            local tabRef = { Btn = tabBtn, Label = tabLabel, Pad = rowPad, RowLayout = rowLayout, Corner = tabBgCorner }
            table.insert(windowObj.TabRefs, tabRef)
            if windowObj.SidebarCollapsed and windowObj.StyleTabRef then
                windowObj.StyleTabRef(tabRef)
            end
        end

        -- declare before the hover handlers so they capture this local instead
        -- of a nil global, otherwise MouseLeave always fades the active tab
        local tabObj = nil

        track(tabBtn.MouseEnter:Connect(function()
            if windowObj.CurrentTab == tabObj then return end
            tween(tabBg, {BackgroundTransparency = 0.45, BackgroundColor3 = Theme.Themes.Default.Hover}, 0.18, Enum.EasingStyle.Sine)
            tween(tabGlow, {ImageTransparency = 0.55}, 0.18, Enum.EasingStyle.Sine)
        end))
        track(tabBtn.MouseLeave:Connect(function()
            if windowObj.CurrentTab == tabObj then return end
            tween(tabBg, {BackgroundTransparency = 1}, 0.18, Enum.EasingStyle.Sine)
            tween(tabGlow, {ImageTransparency = 1}, 0.18, Enum.EasingStyle.Sine)
        end))

        tabObj = {
            Name = name,
            Button = tabBtn,
            Label = tabLabel,
            Icon = tabIcon,
            Background = tabBg,
            Glow = tabGlow,
            SectionDefs = {},
            ContentRoot = nil,
            ContentLayout = nil,
            SectionRefs = nil,
            Loaded = false
        }

        -- fill stays neutral, the accent lives on the icon and label
        local function tabActiveColor()
            return Theme.Themes.Default.Hover:Lerp(Theme.Themes.Default.Text, 0.02)
        end
        function tabObj:Repaint()
            if windowObj.CurrentTab == tabObj then
                tabBg.BackgroundColor3 = tabActiveColor()
                tabBg.BackgroundTransparency = 0.38
                tabGlow.ImageColor3 = Theme.Themes.Default.Container
                tabGlow.ImageTransparency = 0.55
                tabLabel.TextColor3 = Theme.Themes.Default.Accent
                if tabIcon then
                    tabIcon.ImageColor3 = Theme.Themes.Default.Accent
                end
            else
                tabBg.BackgroundColor3 = Theme.Themes.Default.Hover
                tabBg.BackgroundTransparency = 1
                tabGlow.ImageColor3 = Theme.Themes.Default.Container
                tabGlow.ImageTransparency = 1
                tabLabel.TextColor3 = Theme.Themes.Default.SubText
                if tabIcon then
                    tabIcon.ImageColor3 = Theme.Themes.Default.SubText
                end
            end
        end
        table.insert(toggleRefresh, function()
            tabObj:Repaint()
        end)

        local container = contentArea

        -- builds the tab's stuff on first open
        local function BuildTabContent()
        local canvasGroup = mk("CanvasGroup", {
            Parent = container,
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundColor3 = Theme.Themes.Default.Background,
            GroupTransparency = 0
        })
        Theme:Register(canvasGroup, "BackgroundColor3", "Background")
        local scroll = mk("ScrollingFrame", {
            Parent = canvasGroup,
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundColor3 = Theme.Themes.Default.Background,
            BackgroundTransparency = 0,
            ScrollBarThickness = 0,
            CanvasSize = UDim2.new(0, 0, 0, 0)
        })
        Theme:Register(scroll, "BackgroundColor3", "Background")
        Theme:Register(scroll, "ScrollBarImageColor3", "Accent")
        Library._AddEdgeFade(scroll)
        local layout = mk("UIListLayout", {
                Parent = scroll,
                SortOrder = Enum.SortOrder.LayoutOrder,
                Padding = UDim.new(0, 10),
                HorizontalAlignment = Enum.HorizontalAlignment.Center
            })
            mk("UIPadding", {Parent = scroll, PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 20)})
            
            local sectionRefs = {}
            local function RefreshLayout()
                -- width depends on host: full scroll row vs grid column
                for _, sec in ipairs(sectionRefs) do
                    local w = sec.Frame.Parent == scroll and UDim2.new(1, -20) or UDim2.new(1, 0)
                    sec.Frame.Size = UDim2.new(w.X.Scale, w.X.Offset, 0, sec.Layout.AbsoluteContentSize.Y + 28)
                end
                scroll.CanvasSize = UDim2.new(0, 0, 0, layout.AbsoluteContentSize.Y + 20)
            end
            tabObj.RefreshLayout = RefreshLayout
            
            local separators = {}
            for i, secDef in ipairs(tabObj.SectionDefs) do
                if i > 1 then
                    table.insert(separators, addCardSeparator(scroll, (i - 1) * 2))
                end
                local secFrame = mk("Frame", {
                    Parent = scroll,
                    Size = UDim2.new(1, -20, 0, 0),
                    BackgroundTransparency = 0,
                    LayoutOrder = (i - 1) * 2 + 1
                })
                Theme:Register(secFrame, "BackgroundColor3", "Section")
                mk("UICorner", {Parent = secFrame, CornerRadius = UDim.new(0, 12)})
                Theme:Register(mk("UIStroke", {Parent = secFrame, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.5}), "Color", "Border")
                
                local secLayout = mk("UIListLayout", {
                    Parent = secFrame,
                    SortOrder = Enum.SortOrder.LayoutOrder,
                    Padding = UDim.new(0, 10)
                })
                local secPadding = mk("UIPadding", {
                    Parent = secFrame,
                    PaddingTop = UDim.new(0, 14),
                    PaddingBottom = UDim.new(0, 14),
                    PaddingLeft = UDim.new(0, 14),
                    PaddingRight = UDim.new(0, 14)
                })
                
                -- title + icon share one header frame. if the icon were a direct child of
        -- secFrame the UIListLayout would turn it into a separate row
        local secHeader = mk("Frame", {
            Parent = secFrame,
            Size = UDim2.new(1, 0, 0, 24),
            BackgroundTransparency = 1
        })
        mk("UIListLayout", {
            Parent = secHeader,
            SortOrder = Enum.SortOrder.LayoutOrder,
            FillDirection = Enum.FillDirection.Horizontal,
            VerticalAlignment = Enum.VerticalAlignment.Center,
            Padding = UDim.new(0, 8)
        })
        if secDef.Icon then
            mkIcon(secDef.Icon, secHeader, 14, "Accent", {
                LayoutOrder = 1,
                ImageTransparency = 0.1
            })
        end
        local secTitle = mk("TextLabel", {
            Parent = secHeader,
            Size = UDim2.new(1, secDef.Icon and -22 or 0, 1, 0),
            BackgroundTransparency = 1,
            Text = secDef.Name,
            Font = Enum.Font.GothamBold,
            TextSize = 14,
            TextStrokeTransparency = 1,
            TextXAlignment = Enum.TextXAlignment.Left,
            LayoutOrder = 2
        })
        Theme:Register(secTitle, "TextColor3", "Text")
                
                local divider = mk("Frame", {
                    Parent = secFrame,
                    Size = UDim2.new(1, 0, 0, 1),
                    BackgroundTransparency = 0.5,
                    BorderSizePixel = 0
                })
                Theme:Register(divider, "BackgroundColor3", "Border")
                
                for _, compDef in ipairs(secDef.Components) do
                    if compDef.Type == "Label" then
                        local lblFrame = mk("Frame", {
                            Parent = secFrame,
                            Size = UDim2.new(1, 0, 0, compDef.Desc and 38 or 20),
                            BackgroundTransparency = 1
                        })
                        local lbl = mk("TextLabel", {
                            Parent = lblFrame,
                            Size = UDim2.new(1, compDef.Icon and -22 or 0, 0, 18),
                            Position = UDim2.new(0, compDef.Icon and 22 or 0, 0, 0),
                            BackgroundTransparency = 1,
                            Text = compDef.Name,
                            Font = Enum.Font.GothamMedium,
                            TextSize = 13,
                            TextXAlignment = Enum.TextXAlignment.Left,
                            TextTruncate = Enum.TextTruncate.AtEnd
                        })
                        Theme:Register(lbl, "TextColor3", "Text")
                        if compDef.Icon then
                            mkIcon(compDef.Icon, lblFrame, 14, "SubText", {
                                Position = UDim2.new(0, 0, 0, 2),
                                ImageTransparency = 0.1
                            })
                        end
                        if compDef.Desc then
                            local desc = mk("TextLabel", {
                                Parent = lblFrame,
                                Size = UDim2.new(1, compDef.Icon and -22 or 0, 0, 16),
                                Position = UDim2.new(0, compDef.Icon and 22 or 0, 0, 20),
                                BackgroundTransparency = 1,
                                Text = compDef.Desc,
                                Font = Enum.Font.GothamMedium,
                                TextSize = 12,
                                TextXAlignment = Enum.TextXAlignment.Left,
                                TextTruncate = Enum.TextTruncate.AtEnd
                            })
                            Theme:Register(desc, "TextColor3", "SubText")
                        end

                    elseif compDef.Type == "Divider" then
                        local line = mk("Frame", {
                            Parent = secFrame,
                            Size = UDim2.new(1, 0, 0, 1),
                            BackgroundTransparency = 0.5,
                            BorderSizePixel = 0
                        })
                        Theme:Register(line, "BackgroundColor3", "Border")

                    elseif compDef.Type == "Button" then
                        local variant = compDef.Variant or "Default"
                        -- every button wears the same neutral surface. the variant
                        -- colour lives in the icon, not the whole background
                        local btn = mk("TextButton", {
                            Parent = secFrame,
                            Size = UDim2.new(1, 0, 0, compDef.Desc and 50 or 32),
                            BackgroundColor3 = Theme.Themes.Default.Container,
                            AutoButtonColor = false,
                            Text = ""
                        })
                        Theme:Register(btn, "BackgroundColor3", "Container")
                        mk("UICorner", {Parent = btn, CornerRadius = UDim.new(0, 8)})
                        local stroke = mk("UIStroke", {Parent = btn, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.5})
                        Theme:Register(stroke, "Color", "Border")

                        local btnRow = mk("Frame", {
                            Parent = btn,
                            Size = UDim2.new(1, 0, 1, 0),
                            BackgroundTransparency = 1
                        })
                        mk("UIListLayout", {
                            Parent = btnRow,
                            SortOrder = Enum.SortOrder.LayoutOrder,
                            FillDirection = Enum.FillDirection.Horizontal,
                            VerticalAlignment = Enum.VerticalAlignment.Center,
                            HorizontalAlignment = compDef.Icon and Enum.HorizontalAlignment.Left or Enum.HorizontalAlignment.Center,
                            Padding = UDim.new(0, 9)
                        })
                        mk("UIPadding", {
                            Parent = btnRow,
                            PaddingLeft = UDim.new(0, compDef.Icon and 12 or 8),
                            PaddingRight = UDim.new(0, 8)
                        })

                        local icon = nil
                        if compDef.Icon then
                            -- variant colours are fixed, only the plain Default icon follows the theme
                            local fixedColor = compDef.IconColor
                            if not fixedColor then
                                if variant == "Accent" then
                                    fixedColor = Theme.Themes.Default.Accent
                                elseif variant == "Danger" then
                                    fixedColor = DANGER
                                end
                            end
                            icon = mkIcon(compDef.Icon, btnRow, 14, fixedColor and nil or "Text", {
                                LayoutOrder = 1,
                                ImageTransparency = 0.1
                            })
                            if icon and fixedColor then
                                pinIconColor(icon, fixedColor)
                            end
                        end
                        local textCol = mk("Frame", {
                            Parent = btnRow,
                            Size = UDim2.new(1, compDef.Icon and -23 or 0, 1, 0),
                            BackgroundTransparency = 1,
                            LayoutOrder = 2
                        })
                        mk("UIListLayout", {
                            Parent = textCol,
                            FillDirection = Enum.FillDirection.Vertical,
                            VerticalAlignment = Enum.VerticalAlignment.Center,
                            Padding = UDim.new(0, 2)
                        })
                        local btnLabel = mk("TextLabel", {
                            Parent = textCol,
                            Size = UDim2.new(1, 0, 0, 17),
                            BackgroundTransparency = 1,
                            Text = compDef.Name,
                            Font = Enum.Font.GothamMedium,
                            TextSize = 13,
                            TextXAlignment = Enum.TextXAlignment.Left,
                            TextTruncate = Enum.TextTruncate.AtEnd
                        })
                        Theme:Register(btnLabel, "TextColor3", "Text")
                        if compDef.Desc then
                            local descLbl = mk("TextLabel", {
                                Parent = textCol,
                                Size = UDim2.new(1, 0, 0, 15),
                                BackgroundTransparency = 1,
                                Text = compDef.Desc,
                                Font = Enum.Font.Gotham,
                                TextSize = 10,
                                TextXAlignment = Enum.TextXAlignment.Left,
                                TextTruncate = Enum.TextTruncate.AtEnd
                            })
                            Theme:Register(descLbl, "TextColor3", "SubText")
                        end

                        local function keepIconColor()
                            if icon and compDef.IconColor and icon.Parent then
                                icon.ImageColor3 = compDef.IconColor
                            end
                        end
                        track(btn.MouseEnter:Connect(function()
                            keepIconColor()
                            tween(btn, {BackgroundColor3 = Theme.Themes.Default.Hover}, 0.2)
                            tween(stroke, {Transparency = 0}, 0.2)
                        end))
                        track(btn.MouseLeave:Connect(function()
                            keepIconColor()
                            tween(btn, {BackgroundColor3 = Theme.Themes.Default.Container}, 0.2)
                            tween(stroke, {Transparency = 0.5}, 0.2)
                        end))
                        track(btn.MouseButton1Down:Connect(function()
                            keepIconColor()
                            tween(btn, {BackgroundColor3 = Theme.Themes.Default.Click}, 0.1)
                        end))
                        track(btn.MouseButton1Up:Connect(function()
                            keepIconColor()
                            tween(btn, {BackgroundColor3 = Theme.Themes.Default.Hover}, 0.1)
                        end))
                        track(btn.MouseButton1Click:Connect(function()
                            if touchDragged() then return end
                            Library:SafeCallback(compDef.Callback)
                        end))
                        
                     elseif compDef.Type == "Toggle" then
                         local tglFrame = mk("Frame", {
                             Parent = secFrame,
                             Size = UDim2.new(1, 0, 0, 32),
                             BackgroundTransparency = 1
                         })
                         local lbl = mk("TextLabel", {
                             Parent = tglFrame,
                             Size = UDim2.new(1, compDef.Icon and -80 or -60, 1, 0),
                             Position = UDim2.new(0, compDef.Icon and 22 or 0, 0, 0),
                             BackgroundTransparency = 1,
                             Text = compDef.Name,
                             Font = Enum.Font.GothamMedium,
                             TextSize = 13,
                             TextXAlignment = Enum.TextXAlignment.Left
                         })
                         Theme:Register(lbl, "TextColor3", "SubText")
                         lbl.Active = true
                         if compDef.Icon then
                             mkIcon(compDef.Icon, tglFrame, 14, "SubText", {
                                 AnchorPoint = Vector2.new(0, 0.5),
                                 Position = UDim2.new(0, 0, 0.5, 0),
                                 ImageTransparency = 0.1
                             })
                         end

                         local boxHeight = 22
                         local boxWidth = 42
                         local box = mk("TextButton", {
                             Parent = tglFrame,
                             Size = UDim2.new(0, boxWidth, 0, boxHeight),
                             Position = UDim2.new(1, -boxWidth, 0.5, -boxHeight/2),
                             Text = "",
                             AutoButtonColor = false
                         })
                         Theme:Register(box, "BackgroundColor3", "Container")
                         mk("UICorner", {Parent = box, CornerRadius = UDim.new(1, 0)})
                         local boxStroke = mk("UIStroke", {Parent = box, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.5})
                         Theme:Register(boxStroke, "Color", "Border")

                         local indSize = 18
                         local indOff = 2
                         local indicator = mk("Frame", {
                             Parent = box,
                             Size = UDim2.new(0, indSize, 0, indSize),
                             Position = UDim2.new(0, indOff, 0.5, -indSize/2)
                         })
                         Theme:Register(indicator, "BackgroundColor3", "SubText")
                         mk("UICorner", {Parent = indicator, CornerRadius = UDim.new(1, 0)})
                         mk("UIGradient", {
                             Parent = indicator,
                             Color = ColorSequence.new({
                                 ColorSequenceKeypoint.new(0, Color3.fromRGB(220, 220, 220)),
                                 ColorSequenceKeypoint.new(1, Color3.fromRGB(255, 255, 255))
                             }),
                             Rotation = 45
                         })

                         local state = flagStart(compDef, compDef.Default or false)
                         if type(state) ~= "boolean" then state = compDef.Default == true end
                         local function updateState(anim)
                             local onPos = UDim2.new(1, -indSize - indOff, 0.5, -indSize/2)
                             local offPos = UDim2.new(0, indOff, 0.5, -indSize/2)
                             if state then
                                 Theme:Register(indicator, "BackgroundColor3", "Background")
                                 Theme:Register(lbl, "TextColor3", "Text")
                                 Theme:Register(box, "BackgroundColor3", "Accent")
                                 if anim then
                                     tween(indicator, {Position = onPos}, 0.22, Enum.EasingStyle.Sine)
                                     tween(box, {BackgroundColor3 = Theme.Themes.Default.Accent}, 0.2)
                                     tween(boxStroke, {Color = Theme.Themes.Default.Accent, Transparency = 1}, 0.2)
                                 else
                                     indicator.Position = onPos
                                     box.BackgroundColor3 = Theme.Themes.Default.Accent
                                     boxStroke.Color = Theme.Themes.Default.Accent
                                     boxStroke.Transparency = 1
                                 end
                             else
                                 Theme:Register(indicator, "BackgroundColor3", "SubText")
                                 Theme:Register(lbl, "TextColor3", "SubText")
                                 Theme:Register(box, "BackgroundColor3", "Container")
                                 if anim then
                                     tween(indicator, {Position = offPos}, 0.22, Enum.EasingStyle.Sine)
                                     tween(box, {BackgroundColor3 = Theme.Themes.Default.Container}, 0.2)
                                     tween(boxStroke, {Color = Theme.Themes.Default.Border, Transparency = 0.5}, 0.2)
                                 else
                                     indicator.Position = offPos
                                     box.BackgroundColor3 = Theme.Themes.Default.Container
                                     boxStroke.Color = Theme.Themes.Default.Border
                                     boxStroke.Transparency = 0.5
                                 end
                             end
                         end

                          updateState(false)
                          table.insert(toggleRefresh, updateState)

                         local function toggle()
                             state = not state
                             updateState(true)
                          Library:SafeCallback(compDef.Callback, state)
                              storeFlag(compDef.Flag, state)
                         end

                         track(box.MouseButton1Click:Connect(function()
                             if touchDragged() then return end
                             toggle()
                         end))
                         -- whole row is tappable, not just the small switch. TextLabel
                         -- has no MouseButton1Click, so tap on release with a drag guard
                         bindTap(lbl, toggle)

                         local flagObj = {
                             Value = state,
                             Default = compDef.Default,
                              Set = function(self, val, silent)
                                  state = val and true or false
                                  self.Value = state
                                  updateState(true)
                                  if not silent then
                                      Library:SafeCallback(compDef.Callback, state)
                                  end
                                  storeFlag(compDef.Flag, state, silent)
                              end
                         }
                         if compDef.Flag then registerFlagObject(compDef.Flag, flagObj) end
                        
                    elseif compDef.Type == "Slider" then
                        local sldFrame = mk("Frame", {
                            Parent = secFrame,
                            Size = UDim2.new(1, 0, 0, 48),
                            BackgroundTransparency = 1,
                            ClipsDescendants = false
                        })
                        local lbl = mk("TextLabel", {
                            Parent = sldFrame,
                            Size = UDim2.new(1, compDef.Icon and -72 or -50, 0, 20),
                            Position = UDim2.new(0, compDef.Icon and 22 or 0, 0, 0),
                            BackgroundTransparency = 1,
                            Text = compDef.Name,
                            Font = Enum.Font.GothamMedium,
                            TextSize = 13,
                            TextXAlignment = Enum.TextXAlignment.Left
                        })
                        Theme:Register(lbl, "TextColor3", "Text")
                        if compDef.Icon then
                            mkIcon(compDef.Icon, sldFrame, 14, "Text", {
                                Position = UDim2.new(0, 0, 0, 3),
                                ImageTransparency = 0.1
                            })
                        end

                        local valLbl = mk("TextLabel", {
                            Parent = sldFrame,
                            Size = UDim2.new(0, 50, 0, 20),
                            Position = UDim2.new(1, -50, 0, 0),
                            BackgroundTransparency = 1,
                            Text = "",
                            Font = Enum.Font.GothamMedium,
                            TextSize = 13,
                            TextXAlignment = Enum.TextXAlignment.Right
                        })
                        Theme:Register(valLbl, "TextColor3", "SubText")

                        local trackHeight = 6
                        local knobSize = 16
                        local trackY = 21

                        local trackBar = mk("Frame", {
                            Parent = sldFrame,
                            Size = UDim2.new(1, 0, 0, trackHeight),
                            Position = UDim2.new(0, 0, 0, trackY),
                            BackgroundColor3 = Theme.Themes.Default.Container,
                            ZIndex = 1
                        })
                        Theme:Register(trackBar, "BackgroundColor3", "Container")
                        mk("UICorner", {Parent = trackBar, CornerRadius = UDim.new(1, 0)})
                        Theme:Register(mk("UIStroke", {Parent = trackBar, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.5}), "Color", "Border")

                        local fill = mk("Frame", {
                            Parent = trackBar,
                            Size = UDim2.new(0, 0, 1, 0),
                            BackgroundColor3 = Theme.Themes.Default.Accent,
                            ZIndex = 2
                        })
                        Theme:Register(fill, "BackgroundColor3", "Accent")
                        mk("UICorner", {Parent = fill, CornerRadius = UDim.new(1, 0)})
                        mk("UIGradient", {
                            Parent = fill,
                            Transparency = NumberSequence.new({
                                NumberSequenceKeypoint.new(0, 0),
                                NumberSequenceKeypoint.new(1, 0.25)
                            }),
                            Rotation = 90
                        })

                        local knobHitboxSize = 24
                        local knobHitbox = mk("TextButton", {
                            Parent = fill,
                            Size = UDim2.new(0, knobHitboxSize, 0, knobHitboxSize),
                            Position = UDim2.new(1, -knobHitboxSize/2, 0.5, -knobHitboxSize/2),
                            BackgroundTransparency = 1,
                            Text = "",
                            AutoButtonColor = false,
                            ZIndex = 4
                        })
                        local knob = mk("Frame", {
                            Parent = knobHitbox,
                            Size = UDim2.new(0, knobSize, 0, knobSize),
                            Position = UDim2.new(0.5, -knobSize/2, 0.5, -knobSize/2),
                            BackgroundColor3 = Theme.Themes.Default.Text,
                            ZIndex = 3
                        })
                        Theme:Register(knob, "BackgroundColor3", "Text")
                        mk("UICorner", {Parent = knob, CornerRadius = UDim.new(1, 0)})
                        local knobStroke = mk("UIStroke", {Parent = knob, Thickness = 2, Color = Theme.Themes.Default.Accent, Transparency = 0})
                        Theme:Register(knobStroke, "Color", "Accent")
                        addShadow(knob, 0.5, 6)

                        local tooltip = mk("Frame", {
                            Parent = knob,
                            Size = UDim2.new(0, 40, 0, 22),
                            Position = UDim2.new(0.5, 0, 0, -28),
                            AnchorPoint = Vector2.new(0.5, 0),
                            BackgroundColor3 = Theme.Themes.Default.Container,
                            ZIndex = 10,
                            Visible = false,
                            ClipsDescendants = false
                        })
                        Theme:Register(tooltip, "BackgroundColor3", "Container")
                        mk("UICorner", {Parent = tooltip, CornerRadius = UDim.new(0, 8)})
                        Theme:Register(mk("UIStroke", {Parent = tooltip, Thickness = 1, Color = Theme.Themes.Default.Accent, Transparency = 0.3}), "Color", "Accent")
                        local tooltipText = mk("TextLabel", {
                            Parent = tooltip,
                            Size = UDim2.new(1, 0, 1, 0),
                            BackgroundTransparency = 1,
                            Text = "",
                            Font = Enum.Font.GothamBold,
                            TextSize = 11,
                            TextXAlignment = Enum.TextXAlignment.Center,
                            TextColor3 = Theme.Themes.Default.Accent,
                            ZIndex = 11
                        })
                        Theme:Register(tooltipText, "TextColor3", "Accent")

                        local dragging = false
                        local hover = false
                        local dragInput = nil
                        local value = flagStart(compDef, compDef.Default or compDef.Min)
                        value = tonumber(value)
                        if not value or value ~= value then value = tonumber(compDef.Default) or compDef.Min end
                        value = math.clamp(math.floor(value), compDef.Min, compDef.Max)
                        local lastFired = value
                        tooltipText.Text = tostring(value)
                        valLbl.Text = tostring(value)

                        local function setKnobSize(size)
                            tween(knob, {Size = UDim2.new(0, size, 0, size), Position = UDim2.new(0.5, -size/2, 0.5, -size/2)}, 0.2, Enum.EasingStyle.Sine)
                        end

                        local function setFill(percent)
                            fill.Size = UDim2.new(percent, 0, 1, 0)
                        end

                        local function update(input)
                            local w = trackBar.AbsoluteSize.X
                            if w == 0 then return end
                            local percent = math.clamp((input.Position.X - trackBar.AbsolutePosition.X) / w, 0, 1)
                            value = math.floor(compDef.Min + (compDef.Max - compDef.Min) * percent)
                            valLbl.Text = tostring(value)
                            tooltipText.Text = tostring(value)
                            setFill(percent)
                            if value ~= lastFired then
                                lastFired = value
                                Library:SafeCallback(compDef.Callback, value)
                                storeFlag(compDef.Flag, value)
                            end
                        end

                        local function startDrag(input)
                            dragging = true
                            dragInput = input
                            tooltip.Visible = true
                            tooltipText.TextTransparency = 1
                            tooltip.Size = UDim2.new(0, 40, 0, 0)
                            tween(tooltip, {Size = UDim2.new(0, 40, 0, 22)}, 0.18, Enum.EasingStyle.Sine)
                            tween(tooltipText, {TextTransparency = 0}, 0.18, Enum.EasingStyle.Sine)
                            setKnobSize(knobSize + 2)
                            tween(knobStroke, {Thickness = 2.5, Transparency = 0}, 0.2)
                            update(input)
                        end

                        local function endDrag()
                            dragging = false
                            dragInput = nil
                            tween(tooltipText, {TextTransparency = 1}, 0.1)
                            tween(tooltip, {Size = UDim2.new(0, 40, 0, 0)}, 0.15, Enum.EasingStyle.Quad)
                            task.delay(0.15, function()
                                if not dragging then
                                    tooltip.Visible = false
                                    tooltipText.TextTransparency = 1
                                end
                            end)
                            setKnobSize(knobSize)
                            if hover then
                                tween(knobStroke, {Thickness = 2, Transparency = 0.15}, 0.2)
                            else
                                tween(knobStroke, {Thickness = 2, Transparency = 0.3}, 0.2)
                            end
                        end

                        track(knobHitbox.MouseEnter:Connect(function()
                            hover = true
                            if not dragging then
                                tween(knobStroke, {Thickness = 2, Transparency = 0.15}, 0.2)
                            end
                        end))
                        track(knobHitbox.MouseLeave:Connect(function()
                            hover = false
                            if not dragging then
                                tween(knobStroke, {Thickness = 2, Transparency = 0.3}, 0.2)
                            end
                        end))
                        -- touch on the knob may be a scroll, not a slider drag:
                        -- don't claim it until the gesture turns horizontal.
                        -- Active=false keeps the knob from sinking the touch so
                        -- the ScrollingFrame can still scroll. mouse is instant
                        local pressInput, pressPos = nil, nil
                        knobHitbox.Active = false
                        track(knobHitbox.InputBegan:Connect(function(input)
                            if dragInput then return end
                            if input.UserInputType == Enum.UserInputType.MouseButton1 then
                                startDrag(input)
                            elseif input.UserInputType == Enum.UserInputType.Touch then
                                pressInput = input
                                pressPos = input.Position
                            end
                        end))
                        track(UserInputService.InputChanged:Connect(function(input)
                            if pressInput and input == pressInput and not dragging then
                                local dx = math.abs(input.Position.X - pressPos.X)
                                local dy = math.abs(input.Position.Y - pressPos.Y)
                                if dx > 8 and dx > dy then
                                    local claimed = pressInput
                                    pressInput = nil
                                    startDrag(claimed)
                                elseif dy > 8 then
                                    pressInput = nil -- vertical: it's a scroll
                                end
                                return
                            end
                            if not dragging then return end
                            -- touch is weird u gotta check which finger or sliders break
                            if input.UserInputType == Enum.UserInputType.Touch and input ~= dragInput then return end
                            if input.UserInputType == Enum.UserInputType.MouseMovement or input.UserInputType == Enum.UserInputType.Touch then
                                update(input)
                            end
                        end))
                        track(UserInputService.InputEnded:Connect(function(input)
                            if pressInput and input == pressInput then
                                pressInput = nil
                                return
                            end
                            if not dragging then return end
                            if input.UserInputType == Enum.UserInputType.Touch and input ~= dragInput then return end
                            if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                                endDrag()
                            end
                        end))

                        local span = math.max(1, compDef.Max - compDef.Min)
                        local percent = math.clamp((value - compDef.Min) / span, 0, 1)
                        setFill(percent)

                        local flagObj = {
                            Value = value,
                            Default = compDef.Default,
                             Set = function(self, val, silent)
                                 local n = tonumber(val)
                                 if not n then return end
                                 value = math.floor(math.clamp(n, compDef.Min, compDef.Max))
                                 lastFired = value
                                 self.Value = value
                                 valLbl.Text = tostring(value)
                                 tooltipText.Text = tostring(value)
                                 local span = math.max(1, compDef.Max - compDef.Min)
                                 local p = math.clamp((value - compDef.Min) / span, 0, 1)
                                 tween(fill, {Size = UDim2.new(p, 0, 1, 0)}, 0.1)
                                 if not silent then
                                     Library:SafeCallback(compDef.Callback, value)
                                 end
                                 storeFlag(compDef.Flag, value, silent)
                             end
                        }
                        if compDef.Flag then registerFlagObject(compDef.Flag, flagObj) end
                        
                    elseif compDef.Type == "Dropdown" then
                        local dpHeight = 52
                        local dpExpanded = 160
                        local dValue = flagStart(compDef, compDef.Default)
                        if type(dValue) ~= "string" and type(dValue) ~= "number" then
                            dValue = compDef.Default
                        end
                        local dpFrame = mk("Frame", {
                            Parent = secFrame,
                            Size = UDim2.new(1, 0, 0, dpHeight),
                            BackgroundTransparency = 1,
                            ClipsDescendants = true
                        })
                        track(dpFrame:GetPropertyChangedSignal("Size"):Connect(function()
                            RefreshLayout()
                        end))
                        local lbl = mk("TextLabel", {
                            Parent = dpFrame,
                            Size = UDim2.new(1, compDef.Icon and -22 or 0, 0, 20),
                            Position = UDim2.new(0, compDef.Icon and 22 or 0, 0, 0),
                            BackgroundTransparency = 1,
                            Text = compDef.Name,
                            Font = Enum.Font.GothamMedium,
                            TextSize = 13,
                            TextXAlignment = Enum.TextXAlignment.Left
                        })
                        Theme:Register(lbl, "TextColor3", "Text")
                        if compDef.Icon then
                            mkIcon(compDef.Icon, dpFrame, 14, "Text", {
                                Position = UDim2.new(0, 0, 0, 3),
                                ImageTransparency = 0.1
                            })
                        end

                        local boxHeight = 28
                        local box = mk("TextButton", {
                            Parent = dpFrame,
                            Size = UDim2.new(1, 0, 0, boxHeight),
                            Position = UDim2.new(0, 0, 0, 24),
                            Text = " " .. tostring(dValue or "Select..."),
                            Font = Enum.Font.GothamMedium,
                            TextSize = 13,
                            TextXAlignment = Enum.TextXAlignment.Left,
                            AutoButtonColor = false
                        })
                        Theme:Register(box, "BackgroundColor3", "Container")
                        Theme:Register(box, "TextColor3", "SubText")
                        mk("UICorner", {Parent = box, CornerRadius = UDim.new(0, 8)})
                        local boxStroke = mk("UIStroke", {Parent = box, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.5})
                        Theme:Register(boxStroke, "Color", "Border")
                        
                        local icon = mkIcon("chevronDown", box, 12, "SubText", {
                            Position = UDim2.new(1, -25, 0, 8)
                        })
                        
                        local dpItems = compDef.Items or {}
                        local listPos = 56
                        local optHeight = 26
                        local listFrame = mk("ScrollingFrame", {
                            Parent = dpFrame,
                            Size = UDim2.new(1, 0, 0, 100),
                            Position = UDim2.new(0, 0, 0, listPos),
                            BackgroundTransparency = 0,
                            BorderSizePixel = 0,
                            ScrollBarThickness = 0,
                            CanvasSize = UDim2.new(0, 0, 0, #dpItems * (optHeight + 2))
                        })
                        Theme:Register(listFrame, "BackgroundColor3", "Background")
                        Library._AddEdgeFade(listFrame)
                        Theme:Register(listFrame, "ScrollBarImageColor3", "Accent")
                        mk("UICorner", {Parent = listFrame, CornerRadius = UDim.new(0, 8)})
                        Theme:Register(mk("UIStroke", {Parent = listFrame, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.5}), "Color", "Border")
                        mk("UIPadding", {
                            Parent = listFrame,
                            PaddingTop = UDim.new(0, 4),
                            PaddingBottom = UDim.new(0, 4),
                            PaddingLeft = UDim.new(0, 4),
                            PaddingRight = UDim.new(0, 4)
                        })
                        
                        local listLayout = mk("UIListLayout", {
                            Parent = listFrame,
                            SortOrder = Enum.SortOrder.LayoutOrder,
                            Padding = UDim.new(0, 2)
                        })
                        
                        local expanded = false
                        local optionBtns = {}

                        local function closeDropdown()
                            if not expanded then return end
                            expanded = false
                            tween(dpFrame, {Size = UDim2.new(1, 0, 0, dpHeight)}, 0.25, Enum.EasingStyle.Quint)
                            tween(icon, {Rotation = 0}, 0.2)
                            tween(boxStroke, {Transparency = 0.5}, 0.2)
                            activeDropdown = nil
                        end
                        
                        -- the list is rebuilt from dpItems, so the contents can be
                        -- swapped after the element is built without reopening the tab
                        local function paintSelection()
                            box.Text = " " .. tostring(dValue or "Select...")
                            for _, data in ipairs(optionBtns) do
                                local on = data.Item == dValue
                                data.Check.Visible = on
                                data.Btn.TextColor3 = on and Theme.Themes.Default.Text or Theme.Themes.Default.SubText
                                Theme:Register(data.Btn, "TextColor3", on and "Text" or "SubText")
                            end
                        end

                        local function renderOptions()
                            for _, data in ipairs(optionBtns) do
                                if data.Btn and data.Btn.Parent then
                                    data.Btn:Destroy()
                                end
                            end
                            optionBtns = {}
                            dpItems = compDef.Items or {}
                            listFrame.CanvasSize = UDim2.new(0, 0, 0, #dpItems * (optHeight + 2))
                            for _, item in ipairs(dpItems) do
                                local opt = mk("TextButton", {
                                    Parent = listFrame,
                                    Size = UDim2.new(1, -4, 0, optHeight),
                                    BackgroundTransparency = 1,
                                    Text = "  " .. item,
                                    Font = Enum.Font.GothamMedium,
                                    TextSize = 13,
                                    TextXAlignment = Enum.TextXAlignment.Left,
                                    TextTruncate = Enum.TextTruncate.AtEnd,
                                    AutoButtonColor = false
                                })
                                mk("UICorner", {Parent = opt, CornerRadius = UDim.new(0, 4)})
                                Theme:Register(opt, "TextColor3", "SubText")

                                local optCheck = mkIcon("check", opt, 14, "Accent", {
                                    Position = UDim2.new(1, -19, 0, 6),
                                    Visible = false,
                                    ZIndex = 2
                                })

                                track(opt.MouseEnter:Connect(function()
                                    opt.TextColor3 = Theme.Themes.Default.Text
                                    opt.BackgroundColor3 = Theme.Themes.Default.Hover
                                    tween(opt, {BackgroundTransparency = 0}, 0.2)
                                end))
                                track(opt.MouseLeave:Connect(function()
                                    if dValue ~= item then
                                        opt.TextColor3 = Theme.Themes.Default.SubText
                                    end
                                    tween(opt, {BackgroundTransparency = 1}, 0.2)
                                end))

                                track(opt.MouseButton1Click:Connect(function()
                                    if touchDragged() then return end
                                    dValue = item
                                    paintSelection()
                                    Library:SafeCallback(compDef.Callback, dValue)
                                    storeFlag(compDef.Flag, dValue)

                                    expanded = false
                                    activeDropdown = nil
                                    tween(dpFrame, {Size = UDim2.new(1, 0, 0, dpHeight)}, 0.25, Enum.EasingStyle.Quint)
                                    tween(icon, {Rotation = 0}, 0.2)
                                    tween(boxStroke, {Transparency = 0.5}, 0.2)
                                end))
                                table.insert(optionBtns, {Btn = opt, Check = optCheck, Item = item})
                            end
                            paintSelection()
                            RefreshLayout()
                        end

                        renderOptions()
                        
                        track(box.MouseButton1Click:Connect(function()
                            if touchDragged() then return end
                            if activeDropdown and activeDropdown.Close ~= closeDropdown then
                                pcall(activeDropdown.Close)
                            end
                            expanded = not expanded
                            if expanded then
                                tween(dpFrame, {Size = UDim2.new(1, 0, 0, dpExpanded)}, 0.25, Enum.EasingStyle.Quint)
                                tween(icon, {Rotation = 180}, 0.2)
                                tween(boxStroke, {Transparency = 0}, 0.2)
                                activeDropdown = {Frame = dpFrame, Close = closeDropdown, Height = dpExpanded}
                            else
                                activeDropdown = nil
                                tween(dpFrame, {Size = UDim2.new(1, 0, 0, dpHeight)}, 0.25, Enum.EasingStyle.Quint)
                                tween(icon, {Rotation = 0}, 0.2)
                                tween(boxStroke, {Transparency = 0.5}, 0.2)
                            end
                        end))
                        
                        local flagObj = {
                            Value = dValue,
                            Default = compDef.Default,
                             Set = function(self, val, silent)
                                 if type(val) ~= "string" and type(val) ~= "number" then
                                     val = compDef.Default
                                 end
                                 dValue = val
                                 self.Value = val
                                 paintSelection()
                                 if not silent then
                                     Library:SafeCallback(compDef.Callback, val)
                                 end
                                 storeFlag(compDef.Flag, val, silent)
                             end,
                             -- swap the visible list without rebuilding the tab.
                             -- keepValue leaves a selection that is gone alone
                             SetItems = function(self, newItems, keepValue)
                                 compDef.Items = newItems or {}
                                 renderOptions()
                                 local found = false
                                 for _, item in ipairs(dpItems) do
                                     if item == dValue then
                                         found = true
                                         break
                                     end
                                 end
                                 if not found and not keepValue then
                                     dValue = dpItems[1]
                                     self.Value = dValue
                                     paintSelection()
                                     storeFlag(compDef.Flag, dValue, true)
                                 end
                             end
                        }
                        if compDef.Flag then registerFlagObject(compDef.Flag, flagObj) end

                    elseif compDef.Type == "Input" then
                        local inpFrame = mk("Frame", {
                            Parent = secFrame,
                            Size = UDim2.new(1, 0, 0, 54),
                            BackgroundTransparency = 1
                        })
                        local lbl = mk("TextLabel", {
                            Parent = inpFrame,
                            Size = UDim2.new(1, compDef.Icon and -22 or 0, 0, 18),
                            Position = UDim2.new(0, compDef.Icon and 22 or 0, 0, 0),
                            BackgroundTransparency = 1,
                            Text = compDef.Name,
                            Font = Enum.Font.GothamMedium,
                            TextSize = 12,
                            TextXAlignment = Enum.TextXAlignment.Left
                        })
                        Theme:Register(lbl, "TextColor3", "Text")
                        if compDef.Icon then
                            mkIcon(compDef.Icon, inpFrame, 14, "Text", {
                                Position = UDim2.new(0, 0, 0, 2),
                                ImageTransparency = 0.1
                            })
                        end

                        local iValue = flagStart(compDef, compDef.Default or "")
                        if type(iValue) ~= "string" then
                            if type(iValue) == "number" then
                                iValue = tostring(iValue)
                            elseif type(compDef.Default) == "string" then
                                iValue = compDef.Default
                            else
                                iValue = ""
                            end
                        end
                        local inp = mk("TextBox", {
                            Parent = inpFrame,
                            Size = UDim2.new(1, 0, 0, 32),
                            Position = UDim2.new(0, 0, 0, 22),
                            BackgroundColor3 = Theme.Themes.Default.Container,
                            BorderSizePixel = 0,
                            Text = iValue,
                            PlaceholderText = compDef.Placeholder or "",
                            TextSize = 11,
                            TextXAlignment = Enum.TextXAlignment.Left,
                            ClearTextOnFocus = false
                        })
                        Theme:Register(inp, "BackgroundColor3", "Container")
                        Theme:Register(inp, "TextColor3", "Text")
                        -- placeholder stays muted neutral, never accent
                        local function paintPlaceholder()
                            inp.PlaceholderColor3 = Theme.Themes.Default.SubText:Lerp(Theme.Themes.Default.Background, 0.4)
                        end
                        paintPlaceholder()
                        table.insert(toggleRefresh, paintPlaceholder)
                        mk("UICorner", {Parent = inp, CornerRadius = UDim.new(0, 8)})
                        mk("UIPadding", {Parent = inp, PaddingLeft = UDim.new(0, 11), PaddingRight = UDim.new(0, 8)})
                        local inpStroke = mk("UIStroke", {Parent = inp, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.5})
                        Theme:Register(inpStroke, "Color", "Border")

                        -- focus just tightens the neutral border, no accent glow
                        track(inp.Focused:Connect(function()
                            tween(inpStroke, {Transparency = 0.2}, 0.15)
                        end))
                        track(inp.FocusLost:Connect(function()
                            tween(inpStroke, {Transparency = 0.5}, 0.2)
                            local newVal = inp.Text
                            if newVal ~= iValue then
                                iValue = newVal
                                Library:SafeCallback(compDef.Callback, iValue)
                                storeFlag(compDef.Flag, iValue)
                            end
                        end))

                        local inpFlag = {
                            Value = iValue,
                            Default = compDef.Default,
                            Set = function(self, val, silent)
                                iValue = tostring(val or "")
                                self.Value = iValue
                                inp.Text = iValue
                                if not silent then
                                    Library:SafeCallback(compDef.Callback, iValue)
                                end
                                storeFlag(compDef.Flag, iValue, silent)
                            end
                        }
                        if compDef.Flag then registerFlagObject(compDef.Flag, inpFlag) end

                    elseif compDef.Type == "Keybind" then
                        local kbFrame = mk("Frame", {
                            Parent = secFrame,
                            Size = UDim2.new(1, 0, 0, 32),
                            BackgroundTransparency = 1
                        })
                        local lbl = mk("TextLabel", {
                            Parent = kbFrame,
                            Size = UDim2.new(1, compDef.Icon and -122 or -100, 1, 0),
                            Position = UDim2.new(0, compDef.Icon and 22 or 0, 0, 0),
                            BackgroundTransparency = 1,
                            Text = compDef.Name,
                            Font = Enum.Font.GothamMedium,
                            TextSize = 13,
                            TextXAlignment = Enum.TextXAlignment.Left,
                            TextTruncate = Enum.TextTruncate.AtEnd
                        })
                        lbl.Active = true
                        Theme:Register(lbl, "TextColor3", "SubText")
                        if compDef.Icon then
                            mkIcon(compDef.Icon, kbFrame, 14, "SubText", {
                                AnchorPoint = Vector2.new(0, 0.5),
                                Position = UDim2.new(0, 0, 0.5, 0),
                                ImageTransparency = 0.1
                            })
                        end

                        local function keybindText(val)
                            if typeof(val) == "EnumItem" and val.EnumType == Enum.KeyCode then
                                return val.Name
                            end
                            return "None"
                        end
                        local kbValue = flagStart(compDef, compDef.Default)
                        if typeof(kbValue) ~= "EnumItem" or kbValue.EnumType ~= Enum.KeyCode then
                            kbValue = compDef.Default
                            if typeof(kbValue) ~= "EnumItem" or kbValue.EnumType ~= Enum.KeyCode then
                                kbValue = nil
                            end
                        end
                        local listening = false
                        local box = mk("TextButton", {
                            Parent = kbFrame,
                            Size = UDim2.new(0, 90, 0, 24),
                            Position = UDim2.new(1, -90, 0.5, -12),
                            BackgroundColor3 = Theme.Themes.Default.Hover,
                            BorderSizePixel = 0,
                            Text = keybindText(kbValue),
                            Font = Enum.Font.GothamMedium,
                            TextSize = 11,
                            TextColor3 = Theme.Themes.Default.Text,
                            AutoButtonColor = false
                        })
                        Theme:Register(box, "BackgroundColor3", "Hover")
                        Theme:Register(box, "TextColor3", "Text")
                        mk("UICorner", {Parent = box, CornerRadius = UDim.new(0, 8)})
                        local boxStroke = mk("UIStroke", {Parent = box, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.35})
                        Theme:Register(boxStroke, "Color", "Border")

                        local function setListening(on)
                            listening = on
                            listeningKeybind = on
                            box.Text = on and "..." or keybindText(kbValue)
                            tween(box, {BackgroundColor3 = on and Theme.Themes.Default.Accent or Theme.Themes.Default.Hover}, 0.2)
                            tween(boxStroke, {Color = on and Theme.Themes.Default.Accent or Theme.Themes.Default.Border, Transparency = on and 0 or 0.35}, 0.2)
                            Theme:Register(box, "BackgroundColor3", on and "Accent" or "Hover")
                            Theme:Register(boxStroke, "Color", on and "Accent" or "Border")
                        end

                        local function handleBindClick()
                            if listening then
                                setListening(false)
                                return
                            end
                            setListening(true)
                        end
                        track(box.MouseButton1Click:Connect(function()
                            if touchDragged() then return end
                            handleBindClick()
                        end))
                        -- TextLabel has no MouseButton1Click, so tap on release with a drag guard
                        bindTap(lbl, handleBindClick)

                        -- grab the next key they press, escape lets em bail
                        local kbConn = nil
                        kbConn = UserInputService.InputBegan:Connect(function(input, processed)
                            if not listening then return end
                            if processed and input.UserInputType ~= Enum.UserInputType.Keyboard then return end

                            if input.KeyCode == Enum.KeyCode.Escape then
                                -- cancelled, put it back how it was
                                setListening(false)
                                return
                            end

                            kbValue = input.KeyCode
                            setListening(false)
                            box.Text = keybindText(kbValue)
                            Library:SafeCallback(compDef.Callback, kbValue)
                            storeFlag(compDef.Flag, kbValue)
                        end)
                        track(kbConn)

                        local kbFlag = {
                            Value = kbValue,
                            Default = compDef.Default,
                            Set = function(self, val, silent)
                                if typeof(val) ~= "EnumItem" or val.EnumType ~= Enum.KeyCode then
                                    val = compDef.Default
                                    if typeof(val) ~= "EnumItem" or val.EnumType ~= Enum.KeyCode then
                                        val = nil
                                    end
                                end
                                kbValue = val
                                self.Value = val
                                listening = false
                                listeningKeybind = false
                                box.Text = keybindText(val)
                                if not silent and val then
                                    Library:SafeCallback(compDef.Callback, val)
                                end
                                storeFlag(compDef.Flag, val, silent)
                            end
                        }
                        if compDef.Flag then registerFlagObject(compDef.Flag, kbFlag) end
                    end
                end
                
                secFrame.Size = UDim2.new(1, -20, 0, secLayout.AbsoluteContentSize.Y + 28)
                table.insert(sectionRefs, {Frame = secFrame, Layout = secLayout, Order = secFrame.LayoutOrder})
            end
            
            scroll.CanvasSize = UDim2.new(0, 0, 0, layout.AbsoluteContentSize.Y + 20)
            -- the canvas must follow the layout: collapsing the sidebar
            -- reflows sections into two columns and changes total height
            track(layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
                scroll.CanvasSize = UDim2.new(0, 0, 0, layout.AbsoluteContentSize.Y + 20)
            end))

            tabObj.ContentRoot = canvasGroup
            tabObj.ContentLayout = layout
            tabObj.ContentScroll = scroll
            tabObj.SectionRefs = sectionRefs
            tabObj.Separators = separators
            -- two-column host for the collapsed rail: two auto-height
            -- columns, odd sections left, even right
            tabObj.GridFrame = mk("Frame", {
                Parent = scroll,
                Size = UDim2.new(1, 0, 0, 0),
                BackgroundTransparency = 1,
                LayoutOrder = 2,
                Visible = false,
                AutomaticSize = Enum.AutomaticSize.Y,
            })
            tabObj.GridCols = {}
            for ci = 1, 2 do
                local col = mk("Frame", {
                    Parent = tabObj.GridFrame,
                    -- edge margins match a single card (10px each side):
                    -- left col at 10, right col at half + gutter/2,
                    -- each (half - 15) wide so the outer edges line up
                    Position = ci == 1 and UDim2.new(0, 10, 0, 0) or UDim2.new(0.5, 5, 0, 0),
                    Size = UDim2.new(0.5, -15, 0, 0),
                    BackgroundTransparency = 1,
                    AutomaticSize = Enum.AutomaticSize.Y,
                })
                mk("UIListLayout", {
                    Parent = col,
                    SortOrder = Enum.SortOrder.LayoutOrder,
                    Padding = UDim.new(0, 10),
                })
                tabObj.GridCols[ci] = col
            end
            if windowObj.SidebarCollapsed and windowObj.ApplyContentGrid then
                windowObj.ApplyContentGrid(tabObj)
            end
        end
        
        -- sections just save what to build, tab builds on first click
        function tabObj:CreateSection(secName, iconName)
            local secDef = {Name = secName, Components = {}, Icon = iconName}
            table.insert(tabObj.SectionDefs, secDef)
            
            local secMethods = {}
            
            local function stateHandle(flagName, default, kind)
                local h = {Value = default, Default = default, Kind = kind}
                h.Get = function()
                    return h.Value
                end
                h.Set = function(_, val)
                    setFlagValue(flagName, val)
                end
                local hs = handleByFlag[flagName]
                if not hs then
                    hs = {}
                    handleByFlag[flagName] = hs
                end
                table.insert(hs, h)
                return h
            end

            function secMethods:CreateButton(a, callback, variant, iconName, iconColor, desc)
                if type(a) == "table" then
                    local o = a
                    a = o.Name or o.Title
                    callback = o.Callback
                    variant = o.Variant
                    iconName = o.Icon
                    iconColor = o.IconColor
                    desc = o.Desc or o.Description
                end
                table.insert(secDef.Components, {Type = "Button", Name = a, Desc = desc, Callback = callback, Variant = variant or "Default", Icon = iconName, IconColor = iconColor})
                return {Type = "Button", Name = a}
            end

            -- just text, no state, nothing to save
            function secMethods:CreateLabel(a, desc, iconName)
                if type(a) == "table" then
                    local o = a
                    a = o.Name or o.Title
                    desc = o.Desc or o.Description
                    iconName = o.Icon
                end
                table.insert(secDef.Components, {Type = "Label", Name = a, Desc = desc, Icon = iconName})
                return {Type = "Label", Name = a}
            end

            function secMethods:CreateDivider()
                table.insert(secDef.Components, {Type = "Divider"})
                return {Type = "Divider"}
            end

            function secMethods:CreateInput(a, default, placeholder, callback, flagName, iconName)
                if type(a) == "table" then
                    local o = a
                    a = o.Name or o.Title
                    default = o.Default
                    placeholder = o.Placeholder
                    callback = o.Callback
                    flagName = o.Flag or o.FlagName
                    iconName = o.Icon
                end
                if not flagName then flagName = nextFlag() end
                registerFlag(flagName, default or "", "Input")
                registerFlagCallback(flagName, callback)
                local h = stateHandle(flagName, default or "", "Input")
                table.insert(secDef.Components, {Type = "Input", Name = a, Default = default or "", Placeholder = placeholder, Callback = callback, Flag = flagName, Icon = iconName})
                return h
            end

            function secMethods:CreateKeybind(a, default, callback, flagName, iconName)
                if type(a) == "table" then
                    local o = a
                    a = o.Name or o.Title
                    default = o.Default
                    callback = o.Callback
                    flagName = o.Flag or o.FlagName
                    iconName = o.Icon
                end
                if not flagName then flagName = nextFlag() end
                registerFlag(flagName, default, "Keybind")
                registerFlagCallback(flagName, callback)
                local h = stateHandle(flagName, default, "Keybind")
                table.insert(secDef.Components, {Type = "Keybind", Name = a, Default = default, Callback = callback, Flag = flagName, Icon = iconName})
                return h
            end

            function secMethods:CreateToggle(a, default, callback, flagName, iconName)
                if type(a) == "table" then
                    local o = a
                    a = o.Name or o.Title
                    default = o.Default
                    callback = o.Callback
                    flagName = o.Flag or o.FlagName
                    iconName = o.Icon
                end
                if not flagName then flagName = nextFlag() end
                registerFlag(flagName, default, "Toggle")
                registerFlagCallback(flagName, callback)
                local h = stateHandle(flagName, default, "Toggle")
                table.insert(secDef.Components, {Type = "Toggle", Name = a, Default = default, Callback = callback, Flag = flagName, Icon = iconName})
                return h
            end

            function secMethods:CreateSlider(a, min, max, default, callback, flagName, iconName)
                if type(a) == "table" then
                    local o = a
                    a = o.Name or o.Title
                    min = o.Min
                    max = o.Max
                    default = o.Default
                    callback = o.Callback
                    flagName = o.Flag or o.FlagName
                    iconName = o.Icon
                end
                if not flagName then flagName = nextFlag() end
                -- table form can leave these out, nil bounds break the clamp
                min = min or 0
                max = max or 100
                if max < min then min, max = max, min end
                registerFlag(flagName, default, "Slider")
                registerFlagCallback(flagName, callback)
                flagDefs[flagName].Min = min
                flagDefs[flagName].Max = max
                local h = stateHandle(flagName, default, "Slider")
                table.insert(secDef.Components, {Type = "Slider", Name = a, Min = min, Max = max, Default = default, Callback = callback, Flag = flagName, Icon = iconName})
                return h
            end

            function secMethods:CreateDropdown(a, items, default, callback, flagName, iconName)
                if type(a) == "table" then
                    local o = a
                    a = o.Name or o.Title
                    items = o.Items
                    default = o.Default
                    callback = o.Callback
                    flagName = o.Flag or o.FlagName
                    iconName = o.Icon
                end
                if not flagName then flagName = nextFlag() end
                registerFlag(flagName, default, "Dropdown")
                registerFlagCallback(flagName, callback)
                local h = stateHandle(flagName, default, "Dropdown")
                local compDef = {Type = "Dropdown", Name = a, Items = items, Default = default, Callback = callback, Flag = flagName, Icon = iconName}
                table.insert(secDef.Components, compDef)
                -- replace the option list while the tab is already open. an
                -- unbuilt tab just picks the new list up when it builds
                function h:SetItems(newItems, keepValue)
                    compDef.Items = newItems or {}
                    for _, obj in ipairs(savedFlags[flagName] or {}) do
                        if type(obj.SetItems) == "function" then
                            pcall(obj.SetItems, obj, compDef.Items, keepValue)
                        end
                    end
                end
                return h
            end
            
            return secMethods
        end
        
        -- switching tabs
        local function SelectTab()
            if windowObj.switching then return end
            -- search palette owns the screen while open (jumpTo closes
            -- it first, so its own navigation still works)
            if windowObj.SearchOpen then return end
            if windowObj.CurrentTab == tabObj then return end

            windowObj.switching = true

            local oldTab = windowObj.CurrentTab

            local oldTabHideTask = nil
            if oldTab and oldTab.ContentRoot and oldTab.ContentRoot.Parent == contentArea then
    tween(oldTab.ContentRoot, {GroupTransparency = 1}, 0.18, Enum.EasingStyle.Sine)
    oldTabHideTask = task.delay(0.18, function()
        if oldTab.ContentRoot and oldTab.ContentRoot.Parent == contentArea then
            oldTab.ContentRoot.Parent = hiddenContainer
            oldTab.ContentRoot.Visible = false
        end
    end)
                local dimText = Theme.Themes.Default.SubText
                tween(oldTab.Label, {TextColor3 = dimText}, 0.18, Enum.EasingStyle.Sine)
                task.delay(0.18, function()
                    if oldTab.Label and oldTab.Label.Parent then
                        Theme:Register(oldTab.Label, "TextColor3", "SubText")
                    end
                end)
                if oldTab.Icon then
                    tween(oldTab.Icon, {ImageColor3 = dimText}, 0.18, Enum.EasingStyle.Sine)
                    task.delay(0.18, function()
                        if oldTab.Icon and oldTab.Icon.Parent then
                            Theme:Register(oldTab.Icon, "ImageColor3", "SubText")
                        end
                    end)
                end
                if oldTab.Background then
                    tween(oldTab.Background, {BackgroundTransparency = 1}, 0.18, Enum.EasingStyle.Sine)
                end
                if oldTab.Glow then
                    tween(oldTab.Glow, {
                        ImageColor3 = Theme.Themes.Default.Container,
                        ImageTransparency = 1
                    }, 0.18, Enum.EasingStyle.Sine)
                end
                local fadingBg, fadingGlow = oldTab.Background, oldTab.Glow
                task.delay(0.18, function()
                    if fadingBg and fadingBg.Parent then fadingBg.BackgroundTransparency = 1 end
                    if fadingGlow and fadingGlow.Parent then fadingGlow.ImageTransparency = 1 end
                end)
                
            end

            windowObj.CurrentTab = tabObj

            if not tabObj.ContentRoot then
                if customBuild then
                    customBuild(tabObj, hiddenContainer)
                else
                    BuildTabContent()
                end
            end

            if not tabObj.ContentRoot then
                -- customBuild forgot the contract, put the previous tab back
                windowObj.CurrentTab = oldTab
                if oldTabHideTask then task.cancel(oldTabHideTask) end
                if oldTab and oldTab.ContentRoot then
                    oldTab.ContentRoot.Visible = true
                    oldTab.ContentRoot.Parent = contentArea
                    tween(oldTab.ContentRoot, {GroupTransparency = 0}, 0.18, Enum.EasingStyle.Sine)
                end
                if oldTab and oldTab.Repaint then oldTab:Repaint() end
                if tabObj.Repaint then tabObj:Repaint() end
                windowObj.switching = false
                return
            end

            tabObj.ContentRoot.GroupTransparency = 1
            tabObj.ContentRoot.Visible = true
            tabObj.ContentRoot.Parent = contentArea

            tween(tabObj.ContentRoot, {GroupTransparency = 0}, 0.18, Enum.EasingStyle.Sine)

            task.delay(0.18, function()
                if tabObj.ContentRoot and tabObj.ContentRoot.Parent then
                    tabObj.ContentRoot.GroupTransparency = 0
                end
            end)

            local litText = Theme.Themes.Default.Accent
            tween(tabObj.Label, {TextColor3 = litText}, 0.18, Enum.EasingStyle.Sine)
            task.delay(0.18, function()
                if tabObj.Label and tabObj.Label.Parent then
                    Theme:Register(tabObj.Label, "TextColor3", "Accent")
                end
            end)
            if tabObj.Icon then
                tween(tabObj.Icon, {ImageColor3 = litText}, 0.18, Enum.EasingStyle.Sine)
                task.delay(0.18, function()
                    if tabObj.Icon and tabObj.Icon.Parent then
                        Theme:Register(tabObj.Icon, "ImageColor3", "Accent")
                    end
                end)
            end
if tabObj.Background then
                tween(tabObj.Background, {
                    BackgroundColor3 = tabActiveColor(),
                    BackgroundTransparency = 0.38
                }, 0.18, Enum.EasingStyle.Sine)
            end
            if tabObj.Glow then
                tween(tabObj.Glow, {
                    ImageColor3 = Theme.Themes.Default.Container,
                    ImageTransparency = 0.55
                }, 0.18, Enum.EasingStyle.Sine)
            end
            task.delay(0.18, function()
                if tabObj and tabObj.Repaint then
                    tabObj:Repaint()
                end
            end)
            

            task.delay(0.24, function()
                windowObj.switching = false
            end)

            task.defer(function()
                if tabObj.RefreshLayout then
                    tabObj.RefreshLayout()
                end
            end)

            tabObj.Loaded = true
        end
        
        tabObj.Select = SelectTab
        track(tabBtn.MouseButton1Click:Connect(function()
            if touchDragged() then return end
            SelectTab()
        end))
        
        table.insert(self.Tabs, tabObj)
        return tabObj
    end
    
    -- default tabs (home / servers / customize / settings)
    local function BuildHomeTab(tabObj, container)
        local canvasGroup = mk("CanvasGroup", {
            Parent = container,
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundColor3 = Theme.Themes.Default.Background,
            GroupTransparency = 0
        })
        Theme:Register(canvasGroup, "BackgroundColor3", "Background")
        local scroll = mk("ScrollingFrame", {
            Parent = canvasGroup,
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundColor3 = Theme.Themes.Default.Background,
            BackgroundTransparency = 0,
            ScrollBarThickness = 0,
            CanvasSize = UDim2.new(0, 0, 0, 0)
        })
        Theme:Register(scroll, "BackgroundColor3", "Background")
        Theme:Register(scroll, "ScrollBarImageColor3", "Accent")
        Library._AddEdgeFade(scroll)
        local layout = mk("UIListLayout", {
            Parent = scroll,
            SortOrder = Enum.SortOrder.LayoutOrder,
            Padding = UDim.new(0, 12),
            HorizontalAlignment = Enum.HorizontalAlignment.Center
        })
        mk("UIPadding", {Parent = scroll, PaddingTop = UDim.new(0, 10), PaddingBottom = UDim.new(0, 20)})

        -- welcome card: avatar left, name and chips stacked beside it
        local welcomeFrame = mk("Frame", {
            Parent = scroll,
            Size = UDim2.new(1, -20, 0, 0),
            BackgroundTransparency = 0,
            LayoutOrder = 1
        })
        Theme:Register(welcomeFrame, "BackgroundColor3", "Section")
        mk("UICorner", {Parent = welcomeFrame, CornerRadius = UDim.new(0, 12)})
        Theme:Register(mk("UIStroke", {Parent = welcomeFrame, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.5}), "Color", "Border")
        local welcomeLayout = mk("UIListLayout", {
            Parent = welcomeFrame,
            SortOrder = Enum.SortOrder.LayoutOrder,
            Padding = UDim.new(0, 10),
            HorizontalAlignment = Enum.HorizontalAlignment.Left
        })
        mk("UIPadding", {
            Parent = welcomeFrame,
            PaddingTop = UDim.new(0, 18),
            PaddingBottom = UDim.new(0, 18),
            PaddingLeft = UDim.new(0, 16),
            PaddingRight = UDim.new(0, 16)
        })

        -- profile row: avatar left, details stacked to its right
        local hero = mk("Frame", {
            Parent = welcomeFrame,
            Size = UDim2.new(1, 0, 0, 64),
            BackgroundTransparency = 1,
            LayoutOrder = 1
        })
        local avatarImg = mk("ImageLabel", {
            Parent = hero,
            Size = UDim2.new(0, 64, 0, 64),
            Position = UDim2.new(0, 0, 0, 0),
            BackgroundTransparency = 1,
            Image = "rbxasset://textures/ui/GuiImagePlaceholder.png"
        })
        mk("UICorner", {Parent = avatarImg, CornerRadius = UDim.new(1, 0)})
        local avatarStroke = mk("UIStroke", {Parent = avatarImg, Thickness = 2, Color = Theme.Themes.Default.Accent, Transparency = 0.15})
        Theme:Register(avatarStroke, "Color", "Accent")

        local function updateAvatar()
            local thumbType = Enum.ThumbnailType.AvatarBust
            local thumbSize = Enum.ThumbnailSize.Size420x420
            local ok, content, isReady = pcall(function()
                return Players:GetUserThumbnailAsync(LocalPlayer.UserId, thumbType, thumbSize)
            end)
            if not ok then return end
            local tries = 0
            while not isReady and tries < 10 do
                task.wait(0.5)
                local ok2, c, r = pcall(function()
                    return Players:GetUserThumbnailAsync(LocalPlayer.UserId, thumbType, thumbSize)
                end)
                if ok2 then content, isReady = c, r end
                tries = tries + 1
            end
            if avatarImg and avatarImg.Parent then
                avatarImg.Image = content
            end
        end
        task.spawn(updateAvatar)

        local nameStack = mk("Frame", {
            Parent = hero,
            Size = UDim2.new(1, -78, 1, 0),
            Position = UDim2.new(0, 78, 0, 0),
            BackgroundTransparency = 1
        })
        local nameLayout = mk("UIListLayout", {
            Parent = nameStack,
            SortOrder = Enum.SortOrder.LayoutOrder,
            Padding = UDim.new(0, 4),
            VerticalAlignment = Enum.VerticalAlignment.Center
        })

        local greetLbl = mk("TextLabel", {
            Parent = nameStack,
            Size = UDim2.new(1, 0, 0, 24),
            BackgroundTransparency = 1,
            Text = "Welcome, " .. LocalPlayer.DisplayName,
            Font = Enum.Font.GothamBold,
            TextSize = 17,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd,
            LayoutOrder = 1
        })
        Theme:Register(greetLbl, "TextColor3", "Text")

        local userLbl = mk("TextLabel", {
            Parent = nameStack,
            Size = UDim2.new(1, 0, 0, 16),
            BackgroundTransparency = 1,
            Text = "@" .. LocalPlayer.Name,
            Font = Enum.Font.GothamMedium,
            TextSize = 12,
            TextXAlignment = Enum.TextXAlignment.Left,
            LayoutOrder = 2
        })
        Theme:Register(userLbl, "TextColor3", "SubText")

        local badgeRow = mk("Frame", {
            Parent = nameStack,
            Size = UDim2.new(1, 0, 0, 20),
            BackgroundTransparency = 1,
            LayoutOrder = 3
        })
        mk("UIListLayout", {
            Parent = badgeRow,
            SortOrder = Enum.SortOrder.LayoutOrder,
            FillDirection = Enum.FillDirection.Horizontal,
            HorizontalAlignment = Enum.HorizontalAlignment.Left,
            VerticalAlignment = Enum.VerticalAlignment.Center,
            Padding = UDim.new(0, 8)
        })
        local function makeChip(text, order)
            local chip = mk("Frame", {
                Parent = badgeRow,
                Size = UDim2.new(0, 0, 0, 20),
                AutomaticSize = Enum.AutomaticSize.X,
                BackgroundColor3 = Theme.Themes.Default.Container,
                LayoutOrder = order
            })
            Theme:Register(chip, "BackgroundColor3", "Container")
            mk("UICorner", {Parent = chip, CornerRadius = UDim.new(0, 8)})
            mk("UIPadding", {Parent = chip, PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8)})
            local lbl = mk("TextLabel", {
                Parent = chip,
                Size = UDim2.new(0, 0, 1, 0),
                AutomaticSize = Enum.AutomaticSize.X,
                BackgroundTransparency = 1,
                Text = text,
                Font = Enum.Font.GothamMedium,
                TextSize = 11,
                TextXAlignment = Enum.TextXAlignment.Center
            })
            Theme:Register(lbl, "TextColor3", "SubText")
        end
        if LocalPlayer.MembershipType == Enum.MembershipType.Premium then
            makeChip("PREMIUM", 1)
        end
        makeChip(tostring(LocalPlayer.AccountAge) .. " days old", 2)

        local welcomeDivider = mk("Frame", {
            Parent = welcomeFrame,
            Size = UDim2.new(1, 0, 0, 1),
            BackgroundTransparency = 0.5,
            BorderSizePixel = 0,
            LayoutOrder = 2
        })
        Theme:Register(welcomeDivider, "BackgroundColor3", "Border")


        -- script info card, header sits beside its icon instead of above it
        local infoFrame = mk("Frame", {
            Parent = scroll,
            Size = UDim2.new(1, -20, 0, 0),
            BackgroundTransparency = 0,
            LayoutOrder = 3
        })
        Theme:Register(infoFrame, "BackgroundColor3", "Section")
        mk("UICorner", {Parent = infoFrame, CornerRadius = UDim.new(0, 12)})
        Theme:Register(mk("UIStroke", {Parent = infoFrame, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.5}), "Color", "Border")
        local infoLayout = mk("UIListLayout", {
            Parent = infoFrame,
            SortOrder = Enum.SortOrder.LayoutOrder,
            Padding = UDim.new(0, 10)
        })
        mk("UIPadding", {
            Parent = infoFrame,
            PaddingTop = UDim.new(0, 14),
            PaddingBottom = UDim.new(0, 14),
            PaddingLeft = UDim.new(0, 14),
            PaddingRight = UDim.new(0, 14)
        })

        local infoHeader = mk("Frame", {
            Parent = infoFrame,
            Size = UDim2.new(1, 0, 0, 22),
            BackgroundTransparency = 1,
            LayoutOrder = 1
        })
        mk("UIListLayout", {
            Parent = infoHeader,
            SortOrder = Enum.SortOrder.LayoutOrder,
            FillDirection = Enum.FillDirection.Horizontal,
            VerticalAlignment = Enum.VerticalAlignment.Center,
            Padding = UDim.new(0, 8)
        })
        mkIcon("file-text", infoHeader, 14, "Accent", {LayoutOrder = 1, ImageTransparency = 0.1})
        local infoTitle = mk("TextLabel", {
            Parent = infoHeader,
            Size = UDim2.new(1, -22, 1, 0),
            BackgroundTransparency = 1,
            Text = "Script Info",
            Font = Enum.Font.GothamBold,
            TextSize = 14,
            TextXAlignment = Enum.TextXAlignment.Left,
            LayoutOrder = 2
        })
        Theme:Register(infoTitle, "TextColor3", "Text")

        local infoDivider = mk("Frame", {
            Parent = infoFrame,
            Size = UDim2.new(1, 0, 0, 1),
            BackgroundTransparency = 0.5,
            BorderSizePixel = 0,
            LayoutOrder = 2
        })
        Theme:Register(infoDivider, "BackgroundColor3", "Border")

        local scriptInfoBox = mk("TextBox", {
            Parent = infoFrame,
            Size = UDim2.new(1, 0, 0, 84),
            AutomaticSize = Enum.AutomaticSize.Y,
            BackgroundTransparency = 0,
            Text = "No script info provided.",
            Font = Enum.Font.GothamMedium,
            TextSize = 11,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Top,
            TextWrapped = true,
            ClearTextOnFocus = false,
            MultiLine = true,
            TextEditable = false,
            PlaceholderText = "Script information will appear here..."
        })
        scriptInfoBox.LayoutOrder = 3
        Theme:Register(scriptInfoBox, "BackgroundColor3", "Container")
        Theme:Register(scriptInfoBox, "TextColor3", "SubText")
        mk("UICorner", {Parent = scriptInfoBox, CornerRadius = UDim.new(0, 8)})
        Theme:Register(mk("UIStroke", {Parent = scriptInfoBox, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.5}), "Color", "Border")
        mk("UIPadding", {Parent = scriptInfoBox, PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 8), PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8)})

        windowObj.infoBox = scriptInfoBox
        -- hidden, not removed: scripts still write to windowObj.infoBox
        -- (the card just stays out of the home view)
        infoFrame.Visible = false

        -- current game card: place icon, name and creator. fixed height,
        -- icon resolves in the background through the executor's asset
        -- bridge so a missing writefile/getcustomasset just keeps the
        -- placeholder instead of breaking anything
        local gameFrame = mk("Frame", {
            Parent = scroll,
            Size = UDim2.new(1, -20, 0, 74),
            BackgroundTransparency = 0,
            LayoutOrder = 2
        })
        Theme:Register(gameFrame, "BackgroundColor3", "Section")
        mk("UICorner", {Parent = gameFrame, CornerRadius = UDim.new(0, 12)})
        Theme:Register(mk("UIStroke", {Parent = gameFrame, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.5}), "Color", "Border")
        local gameIcon = mk("ImageLabel", {
            Parent = gameFrame,
            Position = UDim2.new(0, 14, 0.5, -22),
            Size = UDim2.new(0, 44, 0, 44),
            BackgroundColor3 = Theme.Themes.Default.Container,
            Image = "rbxasset://textures/ui/GuiImagePlaceholder.png"
        })
        Theme:Register(gameIcon, "BackgroundColor3", "Container")
        mk("UICorner", {Parent = gameIcon, CornerRadius = UDim.new(0, 10)})
        Theme:Register(mk("UIStroke", {Parent = gameIcon, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.4}), "Color", "Border")
        local gameNameLbl = mk("TextLabel", {
            Parent = gameFrame,
            Position = UDim2.new(0, 70, 0, 16),
            Size = UDim2.new(1, -180, 0, 20),
            BackgroundTransparency = 1,
            Text = game.Name,
            Font = Enum.Font.GothamBold,
            TextSize = 15,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd
        })
        Theme:Register(gameNameLbl, "TextColor3", "Text")
        local makerLbl = mk("TextLabel", {
            Parent = gameFrame,
            Position = UDim2.new(0, 70, 0, 38),
            Size = UDim2.new(1, -180, 0, 16),
            BackgroundTransparency = 1,
            Text = "by ...",
            Font = Enum.Font.GothamMedium,
            TextSize = 11,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd
        })
        Theme:Register(makerLbl, "TextColor3", "SubText")
        local placeChip = mk("Frame", {
            Parent = gameFrame,
            AnchorPoint = Vector2.new(1, 0),
            Position = UDim2.new(1, -14, 0, 14),
            Size = UDim2.new(0, 0, 0, 20),
            AutomaticSize = Enum.AutomaticSize.X,
            BackgroundColor3 = Theme.Themes.Default.Container
        })
        Theme:Register(placeChip, "BackgroundColor3", "Container")
        mk("UICorner", {Parent = placeChip, CornerRadius = UDim.new(1, 0)})
        mk("UIPadding", {Parent = placeChip, PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8)})
        Theme:Register(mk("TextLabel", {
            Parent = placeChip,
            Size = UDim2.new(0, 0, 1, 0),
            AutomaticSize = Enum.AutomaticSize.X,
            BackgroundTransparency = 1,
            Text = "place " .. tostring(game.PlaceId),
            Font = Enum.Font.Code,
            TextSize = 10
        }), "TextColor3", "SubText")
        -- live server population, refreshed with the stats loop below
        local playerLbl = mk("TextLabel", {
            Parent = gameFrame,
            AnchorPoint = Vector2.new(1, 0),
            Position = UDim2.new(1, -14, 0, 40),
            Size = UDim2.new(0, 120, 0, 14),
            BackgroundTransparency = 1,
            Text = #Players:GetPlayers() .. "/" .. Players.MaxPlayers .. " players",
            Font = Enum.Font.Code,
            TextSize = 10,
            TextXAlignment = Enum.TextXAlignment.Right
        })
        Theme:Register(playerLbl, "TextColor3", "SubText")
        task.spawn(function()
            local info = nil
            pcall(function()
                info = game:GetService("MarketplaceService"):GetProductInfo(game.PlaceId, Enum.InfoType.Asset)
            end)
            if info then
                if gameNameLbl.Parent then gameNameLbl.Text = info.Name end
                if makerLbl.Parent and info.Creator then makerLbl.Text = "by " .. info.Creator.Name end
            end
            -- the place's own icon asset id renders natively like any
            -- decal (no download, no asset bridge). rbxthumb only as
            -- a backup for places without one
            pcall(function()
                if info and info.IconImageAssetId and info.IconImageAssetId > 0 then
                    gameIcon.Image = "rbxassetid://" .. tostring(info.IconImageAssetId)
                elseif gameIcon.Parent then
                    gameIcon.Image = "rbxthumb://type=GameIcon&id=" .. game.PlaceId .. "&w=512&h=512"
                end
            end)
            pcall(function()
                if not (writefile and getcustomasset and game.HttpGet) then return end
                local raw = game.HttpGet("https://thumbnails.roblox.com/v1/places/gameicons?placeIds=" .. game.PlaceId .. "&returnPolicy=PlaceHolder&size=512x512&format=Png&isCircular=false")
                local data = HttpService:JSONDecode(raw)
                local entry = data and data.data and data.data[1]
                local url = entry and entry.imageUrl
                if not url then return end
                local imgData = game:HttpGet(url)
                if type(imgData) ~= "string" or #imgData < 1000 then return end
                local path = "RUIGameIcon.png"
                writefile(path, imgData)
                local asset = getcustomasset(path)
                if asset and gameIcon.Parent then gameIcon.Image = asset end
            end)
        end)

        -- live stats card: fps, ping, connection and memory, refreshed
        -- a couple of times a second, fps averaged over half-second windows
        local statsFrame = mk("Frame", {
            Parent = scroll,
            Size = UDim2.new(1, -20, 0, 0),
            BackgroundTransparency = 0,
            LayoutOrder = 3
        })
        Theme:Register(statsFrame, "BackgroundColor3", "Section")
        mk("UICorner", {Parent = statsFrame, CornerRadius = UDim.new(0, 12)})
        Theme:Register(mk("UIStroke", {Parent = statsFrame, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.5}), "Color", "Border")
        local statsLayout = mk("UIListLayout", {
            Parent = statsFrame,
            SortOrder = Enum.SortOrder.LayoutOrder,
            Padding = UDim.new(0, 10)
        })
        mk("UIPadding", {
            Parent = statsFrame,
            PaddingTop = UDim.new(0, 14),
            PaddingBottom = UDim.new(0, 14),
            PaddingLeft = UDim.new(0, 14),
            PaddingRight = UDim.new(0, 14)
        })
        local statsHeader = mk("Frame", {
            Parent = statsFrame,
            Size = UDim2.new(1, 0, 0, 22),
            BackgroundTransparency = 1,
            LayoutOrder = 1
        })
        mk("UIListLayout", {
            Parent = statsHeader,
            FillDirection = Enum.FillDirection.Horizontal,
            VerticalAlignment = Enum.VerticalAlignment.Center,
            Padding = UDim.new(0, 8)
        })
        mkIcon("activity", statsHeader, 14, "Accent", {LayoutOrder = 1, ImageTransparency = 0.1})
        Theme:Register(mk("TextLabel", {
            Parent = statsHeader,
            Size = UDim2.new(1, -22, 1, 0),
            BackgroundTransparency = 1,
            Text = "Live Stats",
            Font = Enum.Font.GothamBold,
            TextSize = 14,
            TextXAlignment = Enum.TextXAlignment.Left,
            LayoutOrder = 2
        }), "TextColor3", "Text")
        -- live stats: 2x2 tiles. caption row (icon + label), value row
        -- (big number, quiet unit). hairline stroke, tighter rhythm
        local statGrid = mk("Frame", {
            Parent = statsFrame,
            Size = UDim2.new(1, 0, 0, 0),
            AutomaticSize = Enum.AutomaticSize.Y,
            BackgroundTransparency = 1,
            LayoutOrder = 2
        })
        mk("UIGridLayout", {
            Parent = statGrid,
            CellSize = UDim2.new(0.5, -4, 0, 54),
            CellPadding = UDim2.new(0, 8, 0, 8),
            SortOrder = Enum.SortOrder.LayoutOrder
        })
        local function statTile(iconName, caption, order)
            local tile = mk("Frame", {
                Parent = statGrid,
                BackgroundColor3 = Theme.Themes.Default.Container,
                LayoutOrder = order
            })
            Theme:Register(tile, "BackgroundColor3", "Container")
            mk("UICorner", {Parent = tile, CornerRadius = UDim.new(0, 8)})
            Theme:Register(mk("UIStroke", {Parent = tile, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.65}), "Color", "Border")
            mkIcon(iconName, tile, 11, "SubText", {
                AnchorPoint = Vector2.new(0, 0.5),
                Position = UDim2.new(0, 10, 0, 15),
                ImageTransparency = 0.15
            })
            Theme:Register(mk("TextLabel", {
                Parent = tile,
                Position = UDim2.new(0, 26, 0, 8),
                Size = UDim2.new(1, -32, 0, 14),
                BackgroundTransparency = 1,
                Text = caption,
                Font = Enum.Font.GothamMedium,
                TextSize = 10,
                TextXAlignment = Enum.TextXAlignment.Left
            }), "TextColor3", "SubText")
            local valRow = mk("Frame", {
                Parent = tile,
                Position = UDim2.new(0, 10, 0, 28),
                Size = UDim2.new(1, -20, 0, 20),
                BackgroundTransparency = 1
            })
            mk("UIListLayout", {
                Parent = valRow,
                FillDirection = Enum.FillDirection.Horizontal,
                VerticalAlignment = Enum.VerticalAlignment.Bottom,
                Padding = UDim.new(0, 3)
            })
            local val = mk("TextLabel", {
                Parent = valRow,
                Size = UDim2.new(0, 0, 1, 0),
                AutomaticSize = Enum.AutomaticSize.X,
                BackgroundTransparency = 1,
                Text = "--",
                Font = Enum.Font.GothamBold,
                TextSize = 16
            })
            Theme:Register(val, "TextColor3", "Text")
            local unit = mk("TextLabel", {
                Parent = valRow,
                Size = UDim2.new(0, 0, 1, 0),
                AutomaticSize = Enum.AutomaticSize.X,
                BackgroundTransparency = 1,
                Text = "",
                Font = Enum.Font.GothamMedium,
                TextSize = 9,
                TextYAlignment = Enum.TextYAlignment.Bottom
            })
            Theme:Register(unit, "TextColor3", "SubText")
            return val, unit
        end
        local fpsVal = statTile("zap", "FPS", 1)
        local pingVal, pingUnit = statTile("clock", "Ping", 2)
        local upVal = statTile("timer", "Uptime", 3)
        local memVal, memUnit = statTile("server", "Memory", 4)
        pingUnit.Text = "ms"
        memUnit.Text = "MB"

        -- values stay plain text colour; the numbers are the message
        local frameCount, frameAcc = 0, 0
        track(RunService.RenderStepped:Connect(function(dt)
            frameCount = frameCount + 1
            frameAcc = frameAcc + dt
            if frameAcc >= 0.5 then
                fpsVal.Text = tostring(math.floor(frameCount / frameAcc + 0.5))
                frameCount, frameAcc = 0, 0
            end
        end))
        task.spawn(function()
            while canvasGroup.Parent do
                local ping = 0
                pcall(function()
                    ping = tonumber(game:GetService("Stats").Network.ServerStatsItem["Data Ping"]:GetValue()) or 0
                end)
                pingVal.Text = ping > 0 and string.format("%d", math.floor(ping + 0.5)) or "--"
                local up = math.floor(os.clock() - windowObj.StartClock)
                upVal.Text = string.format("%d:%02d", math.floor(up / 60), up % 60)
                local mem = nil
                pcall(function()
                    mem = game:GetService("Stats"):GetTotalMemoryUsageMb()
                end)
                memVal.Text = mem and string.format("%d", math.floor(mem)) or "--"
                task.wait(1)
            end
        end)

        -- executor / environment card
        local execFrame = mk("Frame", {
            Parent = scroll,
            Size = UDim2.new(1, -20, 0, 0),
            BackgroundTransparency = 0,
            LayoutOrder = 4
        })
        Theme:Register(execFrame, "BackgroundColor3", "Section")
        mk("UICorner", {Parent = execFrame, CornerRadius = UDim.new(0, 12)})
        Theme:Register(mk("UIStroke", {Parent = execFrame, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.5}), "Color", "Border")
        local execLayout = mk("UIListLayout", {
            Parent = execFrame,
            SortOrder = Enum.SortOrder.LayoutOrder,
            Padding = UDim.new(0, 8)
        })
        mk("UIPadding", {
            Parent = execFrame,
            PaddingTop = UDim.new(0, 14),
            PaddingBottom = UDim.new(0, 14),
            PaddingLeft = UDim.new(0, 14),
            PaddingRight = UDim.new(0, 14)
        })
        local execHeader = mk("Frame", {
            Parent = execFrame,
            Size = UDim2.new(1, 0, 0, 22),
            BackgroundTransparency = 1,
            LayoutOrder = 1
        })
        mk("UIListLayout", {
            Parent = execHeader,
            FillDirection = Enum.FillDirection.Horizontal,
            VerticalAlignment = Enum.VerticalAlignment.Center,
            Padding = UDim.new(0, 8)
        })
        mkIcon("keyboard", execHeader, 14, "Accent", {LayoutOrder = 1, ImageTransparency = 0.1})
        Theme:Register(mk("TextLabel", {
            Parent = execHeader,
            Size = UDim2.new(1, -22, 1, 0),
            BackgroundTransparency = 1,
            Text = "Environment",
            Font = Enum.Font.GothamBold,
            TextSize = 14,
            TextXAlignment = Enum.TextXAlignment.Left,
            LayoutOrder = 2
        }), "TextColor3", "Text")
        local function infoRow(label, value, order)
            local row = mk("Frame", {
                Parent = execFrame,
                Size = UDim2.new(1, 0, 0, 18),
                BackgroundTransparency = 1,
                LayoutOrder = order
            })
            Theme:Register(mk("TextLabel", {
                Parent = row,
                Size = UDim2.new(0.45, 0, 1, 0),
                BackgroundTransparency = 1,
                Text = label,
                Font = Enum.Font.GothamMedium,
                TextSize = 11,
                TextXAlignment = Enum.TextXAlignment.Left
            }), "TextColor3", "SubText")
            Theme:Register(mk("TextLabel", {
                Parent = row,
                AnchorPoint = Vector2.new(1, 0),
                Position = UDim2.new(1, 0, 0, 0),
                Size = UDim2.new(0.55, 0, 1, 0),
                BackgroundTransparency = 1,
                Text = value,
                Font = Enum.Font.Code,
                TextSize = 11,
                TextXAlignment = Enum.TextXAlignment.Right,
                TextTruncate = Enum.TextTruncate.AtEnd
            }), "TextColor3", "Text")
        end
        local execName, execVer = "Unknown", ""
        pcall(function()
            local okE, n, v = pcall(identifyexecutor)
            if okE and type(n) == "string" and n ~= "" then
                execName = n
                if type(v) == "string" then execVer = v end
            end
        end)
        infoRow("Executor", execName .. (execVer ~= "" and (" " .. execVer) or ""), 2)
        infoRow("Platform", isConsole and "Console" or (isMobile and "Mobile" or "PC"), 3)

        local function RefreshHomeLayout()
            welcomeFrame.Size = UDim2.new(1, -20, 0, welcomeLayout.AbsoluteContentSize.Y + 36)
            infoFrame.Size = UDim2.new(1, -20, 0, infoLayout.AbsoluteContentSize.Y + 28)
            statsFrame.Size = UDim2.new(1, -20, 0, statsLayout.AbsoluteContentSize.Y + 28)
            execFrame.Size = UDim2.new(1, -20, 0, execLayout.AbsoluteContentSize.Y + 28)
            scroll.CanvasSize = UDim2.new(0, 0, 0, layout.AbsoluteContentSize.Y + 20)
        end
        tabObj.RefreshLayout = RefreshHomeLayout
        track(statsLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
            if tabObj and tabObj.RefreshLayout then
                task.defer(tabObj.RefreshLayout)
            end
        end))
        track(execLayout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
            if tabObj and tabObj.RefreshLayout then
                task.defer(tabObj.RefreshLayout)
            end
        end))
        track(scriptInfoBox:GetPropertyChangedSignal("Size"):Connect(function()
            if tabObj and tabObj.RefreshLayout then
                task.defer(tabObj.RefreshLayout)
            end
        end))

        tabObj.ContentRoot = canvasGroup
        tabObj.ContentLayout = layout

        RefreshHomeLayout()
    end
    
    -- creator card, shared by the about tab. same copy and contacts it carried on
    -- Home, just laid out by the caller now
    local function BuildCreatorCard(parent, layoutOrder)
        local creatorFrame = mk("Frame", {
            Parent = parent,
            Size = UDim2.new(1, 0, 0, 0),
            BackgroundTransparency = 0,
            LayoutOrder = layoutOrder or 1
        })
        Theme:Register(creatorFrame, "BackgroundColor3", "Section")
        mk("UICorner", {Parent = creatorFrame, CornerRadius = UDim.new(0, 12)})
        Theme:Register(mk("UIStroke", {Parent = creatorFrame, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.5}), "Color", "Border")
        local creatorLayout = mk("UIListLayout", {
            Parent = creatorFrame,
            SortOrder = Enum.SortOrder.LayoutOrder,
            Padding = UDim.new(0, 10)
        })
        mk("UIPadding", {
            Parent = creatorFrame,
            PaddingTop = UDim.new(0, 14),
            PaddingBottom = UDim.new(0, 14),
            PaddingLeft = UDim.new(0, 14),
            PaddingRight = UDim.new(0, 14)
        })

        local creatorHeader = mk("Frame", {
            Parent = creatorFrame,
            Size = UDim2.new(1, 0, 0, 22),
            BackgroundTransparency = 1,
            LayoutOrder = 1
        })
        mk("UIListLayout", {
            Parent = creatorHeader,
            SortOrder = Enum.SortOrder.LayoutOrder,
            FillDirection = Enum.FillDirection.Horizontal,
            VerticalAlignment = Enum.VerticalAlignment.Center,
            Padding = UDim.new(0, 8)
        })
        mkIcon("user", creatorHeader, 14, "Accent", {LayoutOrder = 1, ImageTransparency = 0.1})
        local creatorTitle = mk("TextLabel", {
            Parent = creatorHeader,
            Size = UDim2.new(1, -22, 1, 0),
            BackgroundTransparency = 1,
            Text = "Creator",
            Font = Enum.Font.GothamBold,
            TextSize = 14,
            TextXAlignment = Enum.TextXAlignment.Left,
            LayoutOrder = 2
        })
        Theme:Register(creatorTitle, "TextColor3", "Text")

        local creatorDivider = mk("Frame", {
            Parent = creatorFrame,
            Size = UDim2.new(1, 0, 0, 1),
            BackgroundTransparency = 0.5,
            BorderSizePixel = 0,
            LayoutOrder = 2
        })
        Theme:Register(creatorDivider, "BackgroundColor3", "Border")

        local creatorName = mk("TextLabel", {
            Parent = creatorFrame,
            Size = UDim2.new(1, 0, 0, 20),
            BackgroundTransparency = 1,
            Text = "Hi, I'm Ren",
            Font = Enum.Font.GothamBold,
            TextSize = 14,
            TextXAlignment = Enum.TextXAlignment.Left,
            LayoutOrder = 3
        })
        Theme:Register(creatorName, "TextColor3", "Text")

        local creatorBio = mk("TextLabel", {
            Parent = creatorFrame,
            Size = UDim2.new(1, 0, 0, 0),
            AutomaticSize = Enum.AutomaticSize.Y,
            BackgroundTransparency = 1,
            Text = "I make slop scripts as a hobby, messy but it works.",
            Font = Enum.Font.GothamMedium,
            TextSize = 12,
            TextWrapped = true,
            TextXAlignment = Enum.TextXAlignment.Left,
            LayoutOrder = 4
        })
        Theme:Register(creatorBio, "TextColor3", "SubText")

        local creatorSell = mk("TextLabel", {
            Parent = creatorFrame,
            Size = UDim2.new(1, 0, 0, 0),
            AutomaticSize = Enum.AutomaticSize.Y,
            BackgroundTransparency = 1,
            Text = "Selling the source of these scripts, Just message me on Discord.",
            Font = Enum.Font.GothamMedium,
            TextSize = 12,
            TextWrapped = true,
            TextXAlignment = Enum.TextXAlignment.Left,
            LayoutOrder = 5
        })
        Theme:Register(creatorSell, "TextColor3", "SubText")

        local contactFrame = mk("Frame", {
            Parent = creatorFrame,
            Size = UDim2.new(1, 0, 0, 0),
            AutomaticSize = Enum.AutomaticSize.Y,
            BackgroundTransparency = 1,
            LayoutOrder = 6
        })
        mk("UIListLayout", {
            Parent = contactFrame,
            SortOrder = Enum.SortOrder.LayoutOrder,
            Padding = UDim.new(0, 8)
        })
        local function addContact(iconName, label, value, order, copyValue)
            local row = mk("Frame", {
                Parent = contactFrame,
                Size = UDim2.new(1, 0, 0, 26),
                BackgroundTransparency = 1,
                LayoutOrder = order
            })
            mkIcon(iconName, row, 14, "SubText", {
                Position = UDim2.new(0, 0, 0.5, -7),
                ImageTransparency = 0.1
            })
            local key = mk("TextLabel", {
                Parent = row,
                Size = UDim2.new(0, 92, 1, 0),
                Position = UDim2.new(0, 22, 0, 0),
                BackgroundTransparency = 1,
                Text = label,
                Font = Enum.Font.GothamMedium,
                TextSize = 12,
                TextXAlignment = Enum.TextXAlignment.Left
            })
            Theme:Register(key, "TextColor3", "SubText")
            local val = mk("TextLabel", {
                Parent = row,
                Size = UDim2.new(1, -150, 1, 0),
                Position = UDim2.new(0, 114, 0, 0),
                BackgroundTransparency = 1,
                Text = value,
                Font = Enum.Font.GothamMedium,
                TextSize = 12,
                TextXAlignment = Enum.TextXAlignment.Left
            })
            Theme:Register(val, "TextColor3", "Text")

            local copyBtn = mk("TextButton", {
                Parent = row,
                Size = UDim2.new(0, 24, 0, 20),
                Position = UDim2.new(1, -24, 0.5, -10),
                BackgroundColor3 = Theme.Themes.Default.Container,
                BorderSizePixel = 0,
                Text = "",
                AutoButtonColor = false
            })
            Theme:Register(copyBtn, "BackgroundColor3", "Container")
            mk("UICorner", {Parent = copyBtn, CornerRadius = UDim.new(0, 5)})
            mk("UIStroke", {Parent = copyBtn, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.6})
            mkIcon("copy", copyBtn, 11, "SubText", {
                AnchorPoint = Vector2.new(0.5, 0.5),
                Position = UDim2.new(0.5, 0, 0.5, 0),
                ImageTransparency = 0.15
            })
            track(copyBtn.MouseEnter:Connect(function()
                tween(copyBtn, {BackgroundColor3 = Theme.Themes.Default.Hover}, 0.15)
            end))
            track(copyBtn.MouseLeave:Connect(function()
                tween(copyBtn, {BackgroundColor3 = Theme.Themes.Default.Container}, 0.15)
            end))
            track(copyBtn.MouseButton1Click:Connect(function()
                if touchDragged() then return end
                local ok = copyToClipboard(copyValue)
                notifs:Notify("Copied", ok and (label .. " copied.") or "Couldnt copy that.", 3)
            end))
        end
        addContact("discord", "Discord", "@wtf_renn", 1, "https://discord.com/users/619377179318288384")
        addContact("bot", "Discord Server", (DISCORD_INVITE:gsub("https://", "")), 2, DISCORD_INVITE)

        return creatorFrame, creatorLayout
    end

    -- the changelog the About tab renders, newest first. nothing in this file ships
    -- without an entry here, see the note in the header
    local RUI_VERSION = "v2.9"
    local RUI_CHANGELOG = {
        {
            Version = "v3.1",
            Date = "01/02",
            Groups = {
                {Name = "Settings", Items = {
                    "The Customize tab is gone. Its Display controls and Theme Presets now live as the bottom sections of Settings, below the Window controls.",
                    "UI Opacity, Reset to Default, and all twelve theme buttons keep the same flags and saved preferences, so existing ui.cfg files carry over unchanged.",
                    "Config unpacking now validates Keybind, Slider, Toggle, Dropdown and Input values by kind, and every element sanitizes its starting value before building. Keybind labels ignore non-EnumItem values instead of indexing a boolean, and SetKeybind rejects non-key values. Settings built-ins now use stable named flags (antiAfk, enableNotifications, showFab, toggleKeybind, lockWindow, uiOpacity) so old positional config flags cannot land on the wrong control."
                }}
            }
        },
        {
            Version = "v3.0",
            Date = "12/30",
            Groups = {
                {Name = "Teleport queue", Items = {
                    "Queue on teleport no longer depends on a small hard-coded place list. A live FinWare loader session arms the queue in every supported game, and the full place table remains as a manual-run fallback.",
                    "A generated RUI/teleport-boot.lua re-arms itself before loading FinWare, so fast server hops and lobby-to-game routes keep auto-executing even before RUI loads in the next server.",
                    "Rejoin, Server Hop, server-row Join and game-card Join now arm the queue before teleporting. LocalPlayer.OnTeleport covers teleports started by the game itself.",
                    "The teleport boot clears a stale loader duplicate record when the JobId changes, preventing a fast same-place hop from being treated as a duplicate run.",
                    "The Queue toggle gives a direct warning when the executor lacks queue_on_teleport, and reports when the current place is outside the FinWare fallback list."
                }},
                {Name = "Dynamic Island", Items = {
                    "The island self-heals if a config load or delayed callback leaves its visibility flag and ScreenGui state disagreeing.",
                    "The island toggle uses its own dynamicIsland flag and is excluded from per-script config packs, so loading a config can no longer switch the island off behind the Settings row."
                }},
                {Name = "Home", Items = {
                    "The FinWare Discord card now describes the Hub and update/request flow without claiming a fixed supported-game count."
                }},
                {Name = "Text rendering", Items = {
                    "Visible separators and bullet marks are ASCII now, while dropdown chevrons and selected-row checks use image icons. This removes the mojibake and odd A-tilde glyphs some executors showed from UTF-8 punctuation."
                }}
            }
        },
        {
            Version = "v2.9",
            Date = "12/01",
            Groups = {
                {Name = "Config", Items = {
                    "The Config tab list is a picker now: a row selects, the buttons under the list act on it. Load, Star, Rename and Delete are 32px tall, reachable with a thumb instead of a 22px icon inside each row.",
                    "Rows are 36px, the selected one carries an accent rail and accent text, and a star means that config runs on start. Nothing is acted on without a selection, the buttons dim and say so.",
                    "Star keeps one label in both states, the filled glyph and its accent tint show whether the picked config already runs on start.",
                    "Rename keeps the selection on the new name, Delete drops it, and a selection whose file disappeared is cleared on the next rescan.",
                    "The tab breaks its cards on the shared 4px accent bar every other tab uses, not on a 1px hairline of its own."
                }},
                {Name = "Customize", Items = {
                    "The window pop-in ended on the 90% default no matter what was saved, so a re-execute with 100% on the slider looked default. It now lands on the saved opacity, and the shadow starts at the matching transparency."
                }}
            }
        },
        {
            Version = "v2.8",
            Date = "12/01",
            Groups = {
                {Name = "Config", Items = {
                    "Every config call now names the folder it works on. One library instance can serve two scripts with two folders and neither lists the other's saves.",
                    "A window carries its own ConfigFolder, and the Config tab reads and writes that folder instead of the library default.",
                    "New scope rung under the calling script: the chunk the caller was compiled from, =name.lua or @path. A loadstring blob has no stable name and is refused rather than guessed.",
                    "Auto-load: star a config and its folder applies it by itself once its window exists. The star lives in auto.json beside the configs, one per folder, so another script never inherits it.",
                    "SetAutoConfig(name, folder), GetAutoConfig(folder) and ApplyAutoConfig(folder, win) are public. Rename moves Auto, Delete clears it.",
                    "A scope chosen on purpose locks the folder: a second CreateWindow no longer re-detects and moves it. With nothing detectable the folder is RUI/Configs and one console line says so."
                }},
                {Name = "Dialogs", Items = {
                    "The Config tab row gained a star button between Load and the pencil, so the list is Load, star, rename, delete."
                }}
            }
        },
        {
            Version = "v2.7",
            Date = "12/01",
            Groups = {
                {Name = "Config", Items = {
                    "The window Title no longer picks the config folder. It is display text, and several scripts can carry the same one.",
                    "Scope order is now CreateWindow{ConfigScope}, then getgenv().RUI_CONFIG_SCOPE, then the calling script name, then the shared RUI/Configs.",
                    "Scripts that resolve to the same name stay apart: the first to open a folder writes owner.json with its script id, a different id takes <name>-2 up to -12.",
                    "The id is the script Name plus GetFullName, so four scripts all called FinWare still land in four folders. No getcallingscript at all means the plain name is shared.",
                    "writeJson now creates the parent of whatever path it is handed, not just the config folder."
                }}
            }
        },
        {
            Version = "v2.6",
            Date = "12/01",
            Groups = {
                {Name = "Config", Items = {
                    "Configs live in RUI/<scope>/Configs, one folder per script, so two scripts never share a saved setup.",
                    "Scope comes from CreateWindow{ConfigScope}, then getgenv().RUI_CONFIG_SCOPE, then the calling script name, then the window Title.",
                    "With none of those it falls back to the flat RUI/Configs, so a console exec still sees its files.",
                    "SetConfigScope(name), GetConfigScope() and GetConfigFolder() are public; the Config tab prints the folder it writes to.",
                    "Nested folders are created one segment at a time, since makefolder does not always build parents."
                }},
                {Name = "Dialogs", Items = {
                    "Modal Field takes MaxLength; Prompt exposes it as FieldMax.",
                    "Alert(title, content[, opts]) takes Icon, Confirm, ConfirmIcon and Width; the default header icon is info.",
                    "Every dialog entry point is on the library table, so any script that loads RUI can raise the same dialogs."
                }},
                {Name = "Icons", Items = {
                    "One resolver behind every icon slot: a name from GetIcons, a name added with AddIcons/AddImages, a raw rbxassetid:// or http url, or a sheet table {Image, Offset, Size}.",
                    "Tab headers, dialog headers, dialog buttons and the Field icon all go through it."
                }}
            }
        },
        {
            Version = "v2.5",
            Date = "12/01",
            Groups = {
                {Name = "Config", Items = {
                    "Own Config tab between Customize and Settings, built like the servers tab.",
                    "Save card on top, saved configs under it as a scrolling list, one Load and one delete per row, reset last, hairline between cards.",
                    "Saved names are also kept in RUI/Configs/index.json, so the list works on executors with no listfolder at all.",
                    "GetConfigs merges that index with listfolder/listfiles, drops names whose .cfg is gone and folds the result back.",
                    "List height is computed, not measured, so rows are not clipped on the frame the tab is built.",
                    "The empty state names why it is empty: nothing saved, a listing with no .cfg, or a failed listing.",
                    "CreateDropdown handles gained SetItems(items[, keepValue]).",
                    "Each row has Load, a pencil and a red trash, all 22 px with 4 px between them; the row lights up on hover.",
                    "Rename opens a Prompt with the name pre-filled, Enter accepts, the old .cfg is copied to the new name then removed, and the index follows.",
                    "Rename refuses a target that already exists and leaves an unreadable file alone."
                }},
                {Name = "Modals", Items = {
                    "Modal takes Field = {Text, Placeholder, Icon}: one input row, autofocused, Enter runs the confirm action.",
                    "OnConfirm gets the field value as its first argument, and confirm fires once whichever way it was triggered.",
                    "Prompt(opts) is the one field dialog: Title, Content, Icon, Text, Placeholder, FieldIcon, Confirm, Cancel, Danger, OnConfirm(value).",
                    "Confirm(title, content, onConfirm[, opts]) takes Icon, Confirm, ConfirmIcon, Cancel, CancelIcon, Danger; defaults are triangle-alert and check, so every existing confirm gains icons.",
                    "Delete Config uses the trash icon in the header, Delete/trash on the button and the danger fill."
                }},
                {Name = "Flags", Items = {
                    "A flag loaded from a config fires its callback the first time its lazy tab builds, so the feature is actually on.",
                    "GetConfigs lists .cfg files only, and strips a full path down to the file name."
                }},
                {Name = "Customize", Items = {
                    "Loading a config writes its theme to ui.cfg so it survives the next execute."
                }}
            }
        },
        {
            Version = "v2.4",
            Date = "12/01",
            Groups = {
                {Name = "Header", Items = {
                    "Key clock reads the mint keyExpires: counts down, LIFETIME, EXPIRED.",
                    "Expiry is unix seconds; a millisecond stamp folds to seconds."
                }}
            }
        },
        {
            Version = "v2.3",
            Date = "11/30",
            Groups = {
                {Name = "Themes", Items = {
                    "Ember, Vaporwave, Mint, Cyber, Sakura and Slate presets.",
                    "Forest and Ruby get icons that exist (wind, heart)."
                }},
                {Name = "About tab", Items = {
                    "Card separators are the shared section bar: 4 px accent, shadowed.",
                    "Discord Server row carries the real invite and copies it."
                }},
                {Name = "Window", Items = {
                    "Home separators go through addCardSeparator like the other tabs."
                }}
            }
        },
        {
            Version = "v2.2",
            Date = "11/30",
            Groups = {
                {Name = "About tab", Items = {
                    "New About tab after Settings: creator card, library info, this log.",
                    "Creator card moved off Home, same copy and contact buttons."
                }},
                {Name = "Header", Items = {
                    "Key clock chip counts down beside the Discord button, red for the last minute.",
                    "Title truncates instead of running under the header buttons."
                }},
                {Name = "Discord card", Items = {
                    "FinWare card from the header button: banner, mark, invite, join button.",
                    "Join reports Opening Discord, Invite copied or the invite code, then resets.",
                    "Press states match the lib buttons: hover, click, release."
                }},
                {Name = "Customize", Items = {
                    "Theme preset and UI opacity save to RUI/ui.cfg and reload on the next execute.",
                    "Reset to Default stores the defaults so they come back too."
                }},
                {Name = "Window", Items = {
                    "Minimized bar no longer paints or accepts clicks on tabs and content.",
                    "The toggle hint hides while minimized instead of covering the traffic lights."
                }}
            }
        }
    }

    -- about tab: creator card, what the library is, and the changelog
    local function BuildAboutTab(tabObj, container)
        local canvasGroup = mk("CanvasGroup", {
            Parent = container,
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundColor3 = Theme.Themes.Default.Background,
            GroupTransparency = 0
        })
        Theme:Register(canvasGroup, "BackgroundColor3", "Background")
        local scroll = mk("ScrollingFrame", {
            Parent = canvasGroup,
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundColor3 = Theme.Themes.Default.Background,
            BackgroundTransparency = 0,
            ScrollBarThickness = 0,
            CanvasSize = UDim2.new(0, 0, 0, 0)
        })
        Theme:Register(scroll, "BackgroundColor3", "Background")
        Theme:Register(scroll, "ScrollBarImageColor3", "Accent")
        Library._AddEdgeFade(scroll)
        local layout = mk("UIListLayout", {
            Parent = scroll,
            SortOrder = Enum.SortOrder.LayoutOrder,
            Padding = UDim.new(0, 12),
            HorizontalAlignment = Enum.HorizontalAlignment.Center
        })
        mk("UIPadding", {Parent = scroll, PaddingTop = UDim.new(0, 10), PaddingBottom = UDim.new(0, 20)})

        local cards = {}

        local function card(order)
            local frame = mk("Frame", {
                Parent = scroll,
                Size = UDim2.new(1, -20, 0, 0),
                BackgroundTransparency = 0,
                LayoutOrder = order
            })
            Theme:Register(frame, "BackgroundColor3", "Section")
            mk("UICorner", {Parent = frame, CornerRadius = UDim.new(0, 12)})
            Theme:Register(mk("UIStroke", {Parent = frame, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.5}), "Color", "Border")
            local cardLayout = mk("UIListLayout", {
                Parent = frame,
                SortOrder = Enum.SortOrder.LayoutOrder,
                Padding = UDim.new(0, 9)
            })
            mk("UIPadding", {
                Parent = frame,
                PaddingTop = UDim.new(0, 14),
                PaddingBottom = UDim.new(0, 14),
                PaddingLeft = UDim.new(0, 14),
                PaddingRight = UDim.new(0, 14)
            })
            table.insert(cards, {Frame = frame, Layout = cardLayout})
            return frame
        end

        local function header(parent, iconName, text, order)
            local row = mk("Frame", {
                Parent = parent,
                Size = UDim2.new(1, 0, 0, 22),
                BackgroundTransparency = 1,
                LayoutOrder = order
            })
            mk("UIListLayout", {
                Parent = row,
                SortOrder = Enum.SortOrder.LayoutOrder,
                FillDirection = Enum.FillDirection.Horizontal,
                VerticalAlignment = Enum.VerticalAlignment.Center,
                Padding = UDim.new(0, 8)
            })
            mkIcon(iconName, row, 14, "Accent", {LayoutOrder = 1, ImageTransparency = 0.1})
            local lbl = mk("TextLabel", {
                Parent = row,
                Size = UDim2.new(1, -22, 1, 0),
                BackgroundTransparency = 1,
                Text = text,
                Font = Enum.Font.GothamBold,
                TextSize = 14,
                TextXAlignment = Enum.TextXAlignment.Left,
                LayoutOrder = 2
            })
            Theme:Register(lbl, "TextColor3", "Text")
            return row
        end

        local function hairline(parent, order)
            local line = mk("Frame", {
                Parent = parent,
                Size = UDim2.new(1, 0, 0, 1),
                BackgroundTransparency = 0.5,
                BorderSizePixel = 0,
                LayoutOrder = order
            })
            Theme:Register(line, "BackgroundColor3", "Border")
        end


        local function para(parent, text, order, size, themeKey, bold)
            local lbl = mk("TextLabel", {
                Parent = parent,
                Size = UDim2.new(1, 0, 0, 0),
                AutomaticSize = Enum.AutomaticSize.Y,
                BackgroundTransparency = 1,
                Text = text,
                Font = bold and Enum.Font.GothamBold or Enum.Font.GothamMedium,
                TextSize = size or 12,
                TextWrapped = true,
                TextXAlignment = Enum.TextXAlignment.Left,
                LayoutOrder = order
            })
            Theme:Register(lbl, "TextColor3", themeKey or "SubText")
            return lbl
        end

        local function infoRow(parent, label, value, order)
            local row = mk("Frame", {
                Parent = parent,
                Size = UDim2.new(1, 0, 0, 18),
                BackgroundTransparency = 1,
                LayoutOrder = order
            })
            local key = mk("TextLabel", {
                Parent = row,
                Size = UDim2.new(0, 104, 1, 0),
                BackgroundTransparency = 1,
                Text = label,
                Font = Enum.Font.GothamMedium,
                TextSize = 12,
                TextXAlignment = Enum.TextXAlignment.Left
            })
            Theme:Register(key, "TextColor3", "SubText")
            local val = mk("TextLabel", {
                Parent = row,
                Size = UDim2.new(1, -112, 1, 0),
                Position = UDim2.new(0, 112, 0, 0),
                BackgroundTransparency = 1,
                Text = value,
                Font = Enum.Font.GothamMedium,
                TextSize = 12,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextTruncate = Enum.TextTruncate.AtEnd
            })
            Theme:Register(val, "TextColor3", "Text")
        end

        local function bullet(parent, text, order)
            para(parent, "-  " .. text, order, 12, "SubText", false)
        end

        -- creator
        local creatorCard, creatorLayout = BuildCreatorCard(scroll, 1)
        table.insert(cards, {Frame = creatorCard, Layout = creatorLayout})
        addCardSeparator(scroll, 2)

        -- the library itself
        local libCard = card(3)
        header(libCard, "library", "About the RUI Library", 1)
        hairline(libCard, 2)
        para(libCard, "A custom UI framework built and maintained by Ren. One file, no dependencies, every tab and slider drawn from primitives at runtime, so the same menu turns up on an executor with nothing installed.", 3, 12, "SubText")
        para(libCard, "Themes are plain token tables. Swap one and everything registered against it repaints in place, which is how the presets below work.", 4, 12, "SubText")
        infoRow(libCard, "Version", RUI_VERSION, 5)
        infoRow(libCard, "Type", "Single-file Luau UI framework", 6)
        infoRow(libCard, "Components", "Tabs, sections, buttons, toggles, sliders, inputs", 7)
        infoRow(libCard, "Also", "Dropdowns, keybinds, labels, dividers, notifications", 8)
        infoRow(libCard, "Themes", "12 presets, picked in Settings", 9)
        infoRow(libCard, "Header", "Key clock, Discord card, traffic lights", 10)
        addCardSeparator(scroll, 4)

        -- changelog
        local logCard = card(5)
        header(logCard, "list-check", "Changelog", 1)
        hairline(logCard, 2)
        para(logCard, "Newest first. Every change to this file gets an entry here.", 3, 12, "SubText")
        local order = 4
        for entryIndex, entry in ipairs(RUI_CHANGELOG) do
            if entryIndex > 1 then
                hairline(logCard, order)
                order = order + 1
            end
            para(logCard, entry.Version .. "   |   " .. entry.Date, order, 13, "Text", true)
            order = order + 1
            for _, group in ipairs(entry.Groups) do
                para(logCard, group.Name, order, 11, "Accent", true)
                order = order + 1
                for _, item in ipairs(group.Items) do
                    bullet(logCard, item, order)
                    order = order + 1
                end
            end
        end

        local function RefreshAboutLayout()
            for _, c in ipairs(cards) do
                if c.Frame and c.Frame.Parent and c.Layout then
                    c.Frame.Size = UDim2.new(1, -20, 0, c.Layout.AbsoluteContentSize.Y + 28)
                end
            end
            scroll.CanvasSize = UDim2.new(0, 0, 0, layout.AbsoluteContentSize.Y + 20)
        end
        tabObj.RefreshLayout = RefreshAboutLayout
        for _, c in ipairs(cards) do
            if c.Layout then
                track(c.Layout:GetPropertyChangedSignal("AbsoluteContentSize"):Connect(function()
                    if tabObj and tabObj.RefreshLayout then
                        task.defer(tabObj.RefreshLayout)
                    end
                end))
            end
        end

        tabObj.ContentRoot = canvasGroup
        tabObj.ContentLayout = layout

        task.defer(RefreshAboutLayout)
    end

    -- servers tab
    local function BuildServersTab(tabObj, container)
            local canvasGroup = mk("CanvasGroup", {
                Parent = container,
                Size = UDim2.new(1, 0, 1, 0),
                BackgroundColor3 = Theme.Themes.Default.Background,
                GroupTransparency = 0
            })
            Theme:Register(canvasGroup, "BackgroundColor3", "Background")
            local scroll = mk("ScrollingFrame", {
                Parent = canvasGroup,
                Size = UDim2.new(1, 0, 1, 0),
                BackgroundColor3 = Theme.Themes.Default.Background,
                BackgroundTransparency = 0,
                ScrollBarThickness = 0,
                CanvasSize = UDim2.new(0, 0, 0, 0)
            })
            Theme:Register(scroll, "BackgroundColor3", "Background")
            Theme:Register(scroll, "ScrollBarImageColor3", "Accent")
        Library._AddEdgeFade(scroll)
        
        local layout = mk("UIListLayout", {
            Parent = scroll,
            SortOrder = Enum.SortOrder.LayoutOrder,
            Padding = UDim.new(0, 10),
            HorizontalAlignment = Enum.HorizontalAlignment.Center
        })
        mk("UIPadding", {Parent = scroll, PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 20)})
        
        local curFrame = mk("Frame", {
            Parent = scroll,
            Size = UDim2.new(1, -20, 0, 0),
            BackgroundTransparency = 0
        })
        Theme:Register(curFrame, "BackgroundColor3", "Section")
        mk("UICorner", {Parent = curFrame, CornerRadius = UDim.new(0, 8)})
        Theme:Register(mk("UIStroke", {Parent = curFrame, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.5}), "Color", "Border")
        
        local curLayout = mk("UIListLayout", {
            Parent = curFrame,
            SortOrder = Enum.SortOrder.LayoutOrder,
            Padding = UDim.new(0, 8)
        })
        mk("UIPadding", {
            Parent = curFrame, PaddingTop = UDim.new(0, 14), PaddingBottom = UDim.new(0, 14),
            PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 14)
        })
        
        local curHeader = mk("Frame", {
            Parent = curFrame, Size = UDim2.new(1, 0, 0, 24), BackgroundTransparency = 1
        })
        mk("UIListLayout", {
            Parent = curHeader, SortOrder = Enum.SortOrder.LayoutOrder,
            FillDirection = Enum.FillDirection.Horizontal,
            VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, 8)
        })
        mkIcon("server", curHeader, 14, "Accent", {LayoutOrder = 1, ImageTransparency = 0.1})
        local curTitle = mk("TextLabel", {
            Parent = curHeader, Size = UDim2.new(1, -22, 1, 0), BackgroundTransparency = 1,
            Text = "Current Server", Font = Enum.Font.GothamBold, TextSize = 14,
            TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = 2
        })
        Theme:Register(curTitle, "TextColor3", "Text")
        
        local jobIdLbl = mk("TextLabel", {
            Parent = curFrame, Size = UDim2.new(1, 0, 0, 16), BackgroundTransparency = 1,
            Text = "Job ID: " .. game.JobId, Font = Enum.Font.GothamMedium, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left
        })
        Theme:Register(jobIdLbl, "TextColor3", "SubText")
        
        local placeIdLbl = mk("TextLabel", {
            Parent = curFrame, Size = UDim2.new(1, 0, 0, 16), BackgroundTransparency = 1,
            Text = "Place ID: " .. game.PlaceId, Font = Enum.Font.GothamMedium, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left
        })
        Theme:Register(placeIdLbl, "TextColor3", "SubText")
        
        local playerCountLbl = mk("TextLabel", {
            Parent = curFrame, Size = UDim2.new(1, 0, 0, 16), BackgroundTransparency = 1,
            Text = "Players: " .. #Players:GetPlayers() .. " / " .. Players.MaxPlayers,
            Font = Enum.Font.GothamMedium, TextSize = 12, TextXAlignment = Enum.TextXAlignment.Left
        })
        Theme:Register(playerCountLbl, "TextColor3", "SubText")
        
        -- server browser
        local browserFrame = mk("Frame", {
            Parent = scroll,
            Size = UDim2.new(1, -20, 0, 0),
            BackgroundTransparency = 0
        })
        Theme:Register(browserFrame, "BackgroundColor3", "Section")
        mk("UICorner", {Parent = browserFrame, CornerRadius = UDim.new(0, 8)})
        Theme:Register(mk("UIStroke", {Parent = browserFrame, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.5}), "Color", "Border")
        
        local browserLayout = mk("UIListLayout", {
            Parent = browserFrame,
            SortOrder = Enum.SortOrder.LayoutOrder,
            Padding = UDim.new(0, 8)
        })
        mk("UIPadding", {
            Parent = browserFrame, PaddingTop = UDim.new(0, 14), PaddingBottom = UDim.new(0, 14),
            PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 14)
        })
        
        local browserHeader = mk("Frame", {
            Parent = browserFrame, Size = UDim2.new(1, 0, 0, 24), BackgroundTransparency = 1
        })
        mk("UIListLayout", {
            Parent = browserHeader, SortOrder = Enum.SortOrder.LayoutOrder,
            FillDirection = Enum.FillDirection.Horizontal,
            VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, 8)
        })
        mkIcon("list", browserHeader, 14, "Accent", {LayoutOrder = 1, ImageTransparency = 0.1})
        local browserTitle = mk("TextLabel", {
            Parent = browserHeader, Size = UDim2.new(1, -22, 1, 0), BackgroundTransparency = 1,
            Text = "Server Browser", Font = Enum.Font.GothamBold, TextSize = 14,
            TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = 2
        })
        Theme:Register(browserTitle, "TextColor3", "Text")
        
        -- search
        -- icon and text are siblings, UIPadding never indented the TextBox's
        -- own text so the placeholder used to sit on top of the glyph
        local searchFrame = mk("Frame", {
            Parent = browserFrame, Size = UDim2.new(1, 0, 0, 28),
            BackgroundColor3 = Theme.Themes.Default.Container, BorderSizePixel = 0
        })
        Theme:Register(searchFrame, "BackgroundColor3", "Container")
        mk("UICorner", {Parent = searchFrame, CornerRadius = UDim.new(0, 8)})
        local searchStroke = mk("UIStroke", {Parent = searchFrame, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.5})
        Theme:Register(searchStroke, "Color", "Border")
        mkIcon("search", searchFrame, 13, "SubText", {
            Position = UDim2.new(0, 10, 0.5, -7), ImageTransparency = 0.15
        })
        local searchBox = mk("TextBox", {
            Parent = searchFrame, Position = UDim2.new(0, 32, 0, 0), Size = UDim2.new(1, -40, 1, 0),
            BackgroundTransparency = 1,
            Text = "", Font = Enum.Font.GothamMedium, TextSize = 12,
            PlaceholderText = "Search Server ID...",
            ClearTextOnFocus = false, TextXAlignment = Enum.TextXAlignment.Left
        })
        Theme:Register(searchBox, "TextColor3", "SubText")
        
        -- rejoin + hop next to each other
        local btnRow = mk("Frame", {
            Parent = browserFrame, Size = UDim2.new(1, 0, 0, 28), BackgroundTransparency = 1
        })
        local btnRowLayout = mk("UIListLayout", {
            Parent = btnRow, SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 8), FillDirection = Enum.FillDirection.Horizontal, HorizontalAlignment = Enum.HorizontalAlignment.Center
        })
        
        local function makeServerBtn(text, order, iconName)
            local b = mk("TextButton", {
                Parent = btnRow, Size = UDim2.new(0.5, -4, 1, 0),
                BackgroundColor3 = Theme.Themes.Default.Container,
                BorderSizePixel = 0, Text = "", AutoButtonColor = false, LayoutOrder = order
            })
            Theme:Register(b, "BackgroundColor3", "Container")
            mk("UICorner", {Parent = b, CornerRadius = UDim.new(0, 8)})
            local row = mk("Frame", {Parent = b, Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1})
            mk("UIListLayout", {
                Parent = row, SortOrder = Enum.SortOrder.LayoutOrder,
                FillDirection = Enum.FillDirection.Horizontal,
                VerticalAlignment = Enum.VerticalAlignment.Center,
                HorizontalAlignment = Enum.HorizontalAlignment.Center, Padding = UDim.new(0, 8)
            })
            mkIcon(iconName, row, 13, "Text", {LayoutOrder = 1, ImageTransparency = 0.1})
            local lbl = mk("TextLabel", {
                Parent = row, Size = UDim2.new(0, 0, 1, 0), AutomaticSize = Enum.AutomaticSize.X, BackgroundTransparency = 1,
                Text = text, Font = Enum.Font.GothamMedium, TextSize = 12,
                TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = 2
            })
            Theme:Register(lbl, "TextColor3", "Text")
            return b
        end
        local rejoinBtn = makeServerBtn("Rejoin", 1, "rotate-cw")
        local rejoinStroke = mk("UIStroke", {Parent = rejoinBtn, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.5})
        Theme:Register(rejoinStroke, "Color", "Border")
        local hopBtn = makeServerBtn("Server Hop", 2, "shuffle")
        local hopStroke = mk("UIStroke", {Parent = hopBtn, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.5})
        Theme:Register(hopStroke, "Color", "Border")
        
        -- hover for those btns
        local function setupBtnHover(btn, stroke)
            track(btn.MouseEnter:Connect(function()
                btn.BackgroundColor3 = Theme.Themes.Default.Hover
                tween(stroke, {Transparency = 0}, 0.2)
            end))
            track(btn.MouseLeave:Connect(function()
                btn.BackgroundColor3 = Theme.Themes.Default.Container
                tween(stroke, {Transparency = 0.5}, 0.2)
            end))
            track(btn.MouseButton1Down:Connect(function()
                btn.BackgroundColor3 = Theme.Themes.Default.Click
            end))
            track(btn.MouseButton1Up:Connect(function()
                btn.BackgroundColor3 = Theme.Themes.Default.Hover
            end))
        end
        setupBtnHover(rejoinBtn, rejoinStroke)
        setupBtnHover(hopBtn, hopStroke)
        
        track(rejoinBtn.MouseButton1Click:Connect(function()
            if touchDragged() then return end
            fwTeleport("Teleport", game.PlaceId, LocalPlayer)
        end))
        track(hopBtn.MouseButton1Click:Connect(function()
            if touchDragged() then return end
            local s, result = pcall(function()
                return HttpService:JSONDecode(httpGet(string.format("https://games.roblox.com/v1/games/%d/servers/Public?limit=100&sortOrder=Ascending", game.PlaceId)))
            end)
            if s and result and result.data and #result.data > 0 then
                local servers = result.data
                local filtered = {}
                for _, sv in ipairs(servers) do
                    -- skip our own server and full servers so people actually land somewhere
                    if sv.id ~= game.JobId and (sv.playing or 0) < (sv.maxPlayers or 50) then
                        table.insert(filtered, sv.id)
                    end
                end
                if #filtered > 0 then
                    local target = filtered[math.random(1, #filtered)]
                    fwTeleport("TeleportToPlaceInstance", game.PlaceId, target, LocalPlayer)
                else
                    notifs:Notify("Server Hop", "No other servers found.", 3)
                end
            else
                notifs:Notify("Server Hop", "Could not fetch servers.", 3)
            end
        end))
        
        -- sort + refresh row
        local sortOrder = "Desc"
        local sortRow = mk("Frame", {
            Parent = browserFrame, Size = UDim2.new(1, 0, 0, 28), BackgroundTransparency = 1
        })

        local sortDropdown = mk("TextButton", {
            Parent = sortRow, Size = UDim2.new(1, -84, 1, 0), Position = UDim2.new(0, 0, 0, 0),
            BackgroundColor3 = Theme.Themes.Default.Container,
            BorderSizePixel = 0, Text = "", AutoButtonColor = false
        })
        Theme:Register(sortDropdown, "BackgroundColor3", "Container")
        mk("UICorner", {Parent = sortDropdown, CornerRadius = UDim.new(0, 8)})
        local sortRowInner = mk("Frame", {Parent = sortDropdown, Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1})
        mk("UIListLayout", {
            Parent = sortRowInner, SortOrder = Enum.SortOrder.LayoutOrder,
            FillDirection = Enum.FillDirection.Horizontal,
            VerticalAlignment = Enum.VerticalAlignment.Center, Padding = UDim.new(0, 8)
        })
        mk("UIPadding", {Parent = sortRowInner, PaddingLeft = UDim.new(0, 10)})
        mkIcon("arrow-down-up", sortRowInner, 13, "Text", {LayoutOrder = 1, ImageTransparency = 0.1})
        local sortLabel = mk("TextLabel", {
            Parent = sortRowInner, Size = UDim2.new(1, -25, 1, 0), BackgroundTransparency = 1,
            Text = "Sort: Players (high)", Font = Enum.Font.GothamMedium, TextSize = 11,
            TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = 2
        })
        Theme:Register(sortLabel, "TextColor3", "Text")
        local sortStroke = mk("UIStroke", {Parent = sortDropdown, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.5})
        Theme:Register(sortStroke, "Color", "Border")
        setupBtnHover(sortDropdown, sortStroke)

        local refreshBtn = mk("TextButton", {
            Parent = sortRow, Size = UDim2.new(0, 76, 1, 0), Position = UDim2.new(1, -76, 0, 0),
            BackgroundColor3 = Theme.Themes.Default.Container,
            BorderSizePixel = 0, Text = "", AutoButtonColor = false
        })
        Theme:Register(refreshBtn, "BackgroundColor3", "Container")
        mk("UICorner", {Parent = refreshBtn, CornerRadius = UDim.new(0, 8)})
        local refreshRow = mk("Frame", {Parent = refreshBtn, Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1})
        mk("UIListLayout", {
            Parent = refreshRow, SortOrder = Enum.SortOrder.LayoutOrder,
            FillDirection = Enum.FillDirection.Horizontal,
            VerticalAlignment = Enum.VerticalAlignment.Center,
            HorizontalAlignment = Enum.HorizontalAlignment.Center, Padding = UDim.new(0, 8)
        })
        mkIcon("refresh-cw", refreshRow, 13, "Text", {LayoutOrder = 1, ImageTransparency = 0.1})
        local refreshLabel = mk("TextLabel", {
            Parent = refreshRow, Size = UDim2.new(0, 48, 1, 0), BackgroundTransparency = 1,
            Text = "Refresh", Font = Enum.Font.GothamMedium, TextSize = 12,
            TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = 2
        })
        Theme:Register(refreshLabel, "TextColor3", "Text")
        local refreshStroke = mk("UIStroke", {Parent = refreshBtn, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.5})
        Theme:Register(refreshStroke, "Color", "Border")
        setupBtnHover(refreshBtn, refreshStroke)

        local serverListFrame = mk("ScrollingFrame", {
            Parent = browserFrame, Size = UDim2.new(1, 0, 0, 200), BackgroundTransparency = 0,
            ScrollBarThickness = 0, CanvasSize = UDim2.new(0, 0, 0, 0), BorderSizePixel = 0
        })
        Theme:Register(serverListFrame, "BackgroundColor3", "Background")
        Theme:Register(serverListFrame, "ScrollBarImageColor3", "Accent")
        Library._AddEdgeFade(serverListFrame)
        mk("UICorner", {Parent = serverListFrame, CornerRadius = UDim.new(0, 8)})
        Theme:Register(mk("UIStroke", {Parent = serverListFrame, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.5}), "Color", "Border")
        mk("UIPadding", {Parent = serverListFrame, PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 4), PaddingLeft = UDim.new(0, 4), PaddingRight = UDim.new(0, 4)})

        local serverListLayout = mk("UIListLayout", {
            Parent = serverListFrame, SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 4)
        })

        -- connections from each refresh go here so they can be torn down when the
        -- old entries get destroyed, otherwise they pile up in the global list
        local entryConns = {}
        local function clearEntryConns()
            for _, c in ipairs(entryConns) do
                pcall(function() c:Disconnect() end)
            end
            table.clear(entryConns)
        end
        local function trackEntry(c)
            table.insert(entryConns, c)
            return c
        end

        local refreshGen = 0
        local function RefreshServers()
            refreshGen = refreshGen + 1
            local myGen = refreshGen
            clearEntryConns()
            for _, child in ipairs(serverListFrame:GetChildren()) do
                if child:IsA("Frame") or child:IsA("TextLabel") then child:Destroy() end
            end
            local loadingLbl2 = mk("TextLabel", {
                Parent = serverListFrame, Size = UDim2.new(1, -8, 0, 28), BackgroundTransparency = 1,
                Text = "Loading servers...", Font = Enum.Font.GothamMedium, TextSize = 12,
                TextXAlignment = Enum.TextXAlignment.Left
            })
            Theme:Register(loadingLbl2, "TextColor3", "SubText")

            task.spawn(function()
                local servers = {}
                local fetchError = nil
                local apiSort = sortOrder == "Asc" and "Asc" or "Desc"
                local s, result = pcall(function()
                    return HttpService:JSONDecode(httpGet(string.format("https://games.roblox.com/v1/games/%d/servers/Public?limit=100&sortOrder=%s", game.PlaceId, apiSort)))
                end)
                if s and result and result.data then
                    servers = result.data
                elseif type(result) == "table" then
                    fetchError = tostring(result.message or result.errorType or "Server list API rejected the request")
                else
                    fetchError = tostring(result or "Could not reach the server list API")
                end

                if myGen ~= refreshGen then return end

                if loadingLbl2 and loadingLbl2.Parent then
                    loadingLbl2:Destroy()
                end

                local query = searchBox.Text:lower()
                for _, server in ipairs(servers) do
                    local sid = tostring(server.id or "")
                    if query ~= "" and not sid:lower():find(query, 1, true) then
                        continue
                    end
                    local isCurrent = sid == game.JobId
                    local entry = mk("Frame", {
                        Parent = serverListFrame, Size = UDim2.new(1, -4, 0, 32), BackgroundTransparency = 0
                    })
                    -- remember the id so searching can filter without re-fetching
                    entry:SetAttribute("ServerId", sid)
                    Theme:Register(entry, "BackgroundColor3", "Container")
                    mk("UICorner", {Parent = entry, CornerRadius = UDim.new(0, 8)})

                    if isCurrent then
                        Theme:Register(mk("UIStroke", {Parent = entry, Thickness = 1, Color = Theme.Themes.Default.Accent, Transparency = 0, ApplyStrokeMode = Enum.ApplyStrokeMode.Border}), "Color", "Accent")
                    end

                    local idLbl = mk("TextLabel", {
                        Parent = entry, Size = UDim2.new(0.5, -8, 1, 0), Position = UDim2.new(0, 8, 0, 0),
                        BackgroundTransparency = 1, Text = (sid ~= "" and sid or "N/A"),
                        Font = Enum.Font.GothamMedium, TextSize = 11,
                        TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd
                    })
                    Theme:Register(idLbl, "TextColor3", "Text")

                    local pCount = server.playing or 0
                    local pMax = server.maxPlayers or 50
                    local isFull = (not isCurrent) and pCount >= pMax
                    local pLbl = mk("TextLabel", {
                        Parent = entry, Size = UDim2.new(0.2, 0, 1, 0), Position = UDim2.new(0.5, 0, 0, 0),
                        BackgroundTransparency = 1, Text = string.format("%d/%d", pCount, pMax),
                        Font = Enum.Font.GothamMedium, TextSize = 11, TextXAlignment = Enum.TextXAlignment.Right
                    })
                    Theme:Register(pLbl, "TextColor3", pCount >= pMax and "Accent" or "SubText")

                    local joinBtn = mk("TextButton", {
                        Parent = entry, Size = UDim2.new(0, 55, 0, 20), Position = UDim2.new(1, -63, 0.5, -10),
                        Text = isCurrent and "Current" or (isFull and "Full" or "Join"),
                        Font = Enum.Font.GothamMedium, TextSize = 11, AutoButtonColor = false
                    })
                    if isCurrent then
                        Theme:Register(joinBtn, "BackgroundColor3", "Accent")
                        Theme:Register(joinBtn, "TextColor3", "Background")
                    elseif isFull then
                        -- full servers are visible but not joinable
                        Theme:Register(joinBtn, "BackgroundColor3", "Section")
                        Theme:Register(joinBtn, "TextColor3", "SubText")
                    else
                        Theme:Register(joinBtn, "BackgroundColor3", "Container")
                        Theme:Register(joinBtn, "TextColor3", "Text")
                    end
                    mk("UICorner", {Parent = joinBtn, CornerRadius = UDim.new(0, 4)})
                    local joinStroke = mk("UIStroke", {Parent = joinBtn, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.5})
                    Theme:Register(joinStroke, "Color", "Border")

                    if not isCurrent and not isFull then
                        trackEntry(joinBtn.MouseEnter:Connect(function()
                            tween(joinBtn, {BackgroundColor3 = Theme.Themes.Default.Hover}, 0.2)
                            tween(joinStroke, {Transparency = 0}, 0.2)
                        end))
                        trackEntry(joinBtn.MouseLeave:Connect(function()
                            tween(joinBtn, {BackgroundColor3 = Theme.Themes.Default.Container}, 0.2)
                            tween(joinStroke, {Transparency = 0.5}, 0.2)
                        end))
                        trackEntry(joinBtn.MouseButton1Click:Connect(function()
                            if touchDragged() then return end
                            if sid ~= "" then
                                fwTeleport("TeleportToPlaceInstance", game.PlaceId, sid, LocalPlayer)
                            end
                        end))
                    elseif isFull then
                        trackEntry(joinBtn.MouseButton1Click:Connect(function()
                            if touchDragged() then return end
                            notifs:Notify("Servers", "That server is full.", 2)
                        end))
                    else
                        trackEntry(joinBtn.MouseButton1Click:Connect(function()
                            if touchDragged() then return end
                            notifs:Notify("Servers", "You are already in this server.", 2)
                        end))
                    end
                end

                if #servers == 0 then
                    local emptyText = fetchError and ("Failed: " .. tostring(fetchError):sub(1, 80)) or "No servers found."
                    local emptyLbl = mk("TextLabel", {
                        Parent = serverListFrame, Size = UDim2.new(1, -8, 0, 28), BackgroundTransparency = 1,
                        Text = emptyText, Font = Enum.Font.GothamMedium, TextSize = 12,
                        TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left
                    })
                    Theme:Register(emptyLbl, "TextColor3", "SubText")
                end
                serverListFrame.CanvasSize = UDim2.new(0, 0, 0, serverListLayout.AbsoluteContentSize.Y + 8)
            end)
        end

        track(sortDropdown.MouseButton1Click:Connect(function()
            if touchDragged() then return end
            if sortOrder == "Desc" then
                sortOrder = "Asc"
                sortLabel.Text = "Sort: Players (low)"
            else
                sortOrder = "Desc"
                sortLabel.Text = "Sort: Players (high)"
            end
            RefreshServers()
        end))

        track(refreshBtn.MouseButton1Click:Connect(function()
            if touchDragged() then return end
            RefreshServers()
        end))
        
        -- typing filters the list already on screen, no need to hit the API for
        -- every keystroke
        local function FilterServers()
            local query = searchBox.Text:lower()
            for _, child in ipairs(serverListFrame:GetChildren()) do
                if child:IsA("Frame") then
                    local sid = child:GetAttribute("ServerId")
                    if sid then
                        child.Visible = query == "" or tostring(sid):lower():find(query, 1, true) ~= nil
                    end
                end
            end
        end
        local searchTimer = nil
        cancelServerSearch = function()
            if searchTimer then task.cancel(searchTimer) end
            searchTimer = nil
        end
        track(searchBox:GetPropertyChangedSignal("Text"):Connect(function()
            if searchTimer then task.cancel(searchTimer) end
            searchTimer = task.delay(0.12, function()
                searchTimer = nil
                FilterServers()
            end)
        end))
        
        local function RefreshServersLayout()
            curFrame.Size = UDim2.new(1, -20, 0, curLayout.AbsoluteContentSize.Y + 28)
            browserFrame.Size = UDim2.new(1, -20, 0, browserLayout.AbsoluteContentSize.Y + 28)
            scroll.CanvasSize = UDim2.new(0, 0, 0, layout.AbsoluteContentSize.Y + 20)
        end
        tabObj.RefreshLayout = RefreshServersLayout

        tabObj.ContentRoot = canvasGroup
        tabObj.ContentLayout = layout
        
        RefreshServers()
        task.delay(0.5, RefreshServersLayout)
    end

    -- config tab: save on top, the saved list under it, reset last. deliberately
    -- built by hand instead of the section stack so the list can scroll and the
    -- row buttons can sit next to each other
    local function BuildConfigTab(tabObj, container)
        local canvasGroup = mk("CanvasGroup", {
            Parent = container,
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundColor3 = Theme.Themes.Default.Background,
            GroupTransparency = 0
        })
        Theme:Register(canvasGroup, "BackgroundColor3", "Background")

        local scroll = mk("ScrollingFrame", {
            Parent = canvasGroup,
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundColor3 = Theme.Themes.Default.Background,
            BackgroundTransparency = 0,
            ScrollBarThickness = 0,
            CanvasSize = UDim2.new(0, 0, 0, 0)
        })
        Theme:Register(scroll, "BackgroundColor3", "Background")
        Theme:Register(scroll, "ScrollBarImageColor3", "Accent")
        Library._AddEdgeFade(scroll)

        local layout = mk("UIListLayout", {
            Parent = scroll,
            SortOrder = Enum.SortOrder.LayoutOrder,
            Padding = UDim.new(0, 8),
            HorizontalAlignment = Enum.HorizontalAlignment.Center
        })
        mk("UIPadding", {Parent = scroll, PaddingTop = UDim.new(0, 8), PaddingBottom = UDim.new(0, 20)})

        -- same card surface the servers tab uses. header children are placed by
        -- hand, a list layout there would undo the right hand controls
        local function makeCard(order, iconName, titleText, rightGap)
            local card = mk("Frame", {
                Parent = scroll,
                Size = UDim2.new(1, -20, 0, 0),
                BackgroundTransparency = 0,
                LayoutOrder = order
            })
            Theme:Register(card, "BackgroundColor3", "Section")
            mk("UICorner", {Parent = card, CornerRadius = UDim.new(0, 8)})
            Theme:Register(mk("UIStroke", {Parent = card, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.5}), "Color", "Border")

            local cardLayout = mk("UIListLayout", {
                Parent = card,
                SortOrder = Enum.SortOrder.LayoutOrder,
                Padding = UDim.new(0, 8)
            })
            mk("UIPadding", {
                Parent = card, PaddingTop = UDim.new(0, 14), PaddingBottom = UDim.new(0, 14),
                PaddingLeft = UDim.new(0, 14), PaddingRight = UDim.new(0, 14)
            })

            local header = mk("Frame", {
                Parent = card, Size = UDim2.new(1, 0, 0, 24), BackgroundTransparency = 1, LayoutOrder = 1
            })
            mkIcon(iconName, header, 14, "Accent", {Position = UDim2.new(0, 0, 0.5, -7), ImageTransparency = 0.1})
            local titleLbl = mk("TextLabel", {
                Parent = header, Position = UDim2.new(0, 22, 0, 0),
                Size = UDim2.new(1, -22 - (rightGap or 0), 1, 0), BackgroundTransparency = 1,
                Text = titleText, Font = Enum.Font.GothamBold, TextSize = 14,
                TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd
            })
            Theme:Register(titleLbl, "TextColor3", "Text")
            return card, cardLayout, header
        end

        -- neutral surface, colour only in the glyph, same rule as the sections
        local function dressButton(btn, text, iconName, tint, iconSize)
            mk("UICorner", {Parent = btn, CornerRadius = UDim.new(0, 8)})
            local stroke = mk("UIStroke", {Parent = btn, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.5})
            Theme:Register(stroke, "Color", "Border")
            local row = mk("Frame", {Parent = btn, Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1})
            mk("UIListLayout", {
                Parent = row, SortOrder = Enum.SortOrder.LayoutOrder,
                FillDirection = Enum.FillDirection.Horizontal,
                VerticalAlignment = Enum.VerticalAlignment.Center,
                HorizontalAlignment = Enum.HorizontalAlignment.Center, Padding = UDim.new(0, 8)
            })
            if iconName then
                local icon = mkIcon(iconName, row, iconSize or 13, "Text", {LayoutOrder = 1, ImageTransparency = 0.1})
                if icon and tint then pinIconColor(icon, tint) end
            end
            local lbl = mk("TextLabel", {
                Parent = row, Size = UDim2.new(0, 0, 1, 0), AutomaticSize = Enum.AutomaticSize.X,
                BackgroundTransparency = 1, Text = text, Font = Enum.Font.GothamMedium, TextSize = 12,
                TextXAlignment = Enum.TextXAlignment.Left, LayoutOrder = 2
            })
            Theme:Register(lbl, "TextColor3", "Text")
            return stroke
        end

        -- colour is read at event time so a theme swap between build and hover
        -- does not leave an old surface behind. the lift is taken from the
        -- button's own base, so a hovered button still reads above a hovered
        -- row instead of landing on the same Hover colour as the surface
        local function hover(btn, stroke, tracker, baseKey)
            tracker(btn.MouseEnter:Connect(function()
                local base = Theme.Themes.Default[baseKey or "Container"]
                btn.BackgroundColor3 = base:Lerp(Color3.new(1, 1, 1), 0.09)
                tween(stroke, {Transparency = 0}, 0.2)
            end))
            tracker(btn.MouseLeave:Connect(function()
                btn.BackgroundColor3 = Theme.Themes.Default[baseKey or "Container"]
                tween(stroke, {Transparency = 0.5}, 0.2)
            end))
        end

        -- the selection outlives the rows: they are rebuilt on every rescan.
        -- declared before clearRowConns on purpose, a local declared after a
        -- function that reads it compiles to a global read and stays nil
        local selectedName = nil
        local rowPainters = {}
        local syncActions

        -- rows are destroyed and rebuilt on every rescan, their connections go with them
        local rowConns = {}
        local function trackRow(c)
            table.insert(rowConns, c)
            return c
        end
        local function clearRowConns()
            for _, c in ipairs(rowConns) do
                pcall(function() c:Disconnect() end)
            end
            table.clear(rowConns)
            table.clear(rowPainters)
        end

        local renderList, RefreshConfigLayout

        local saveCard, saveLayout = makeCard(10, "save", "Save Current")
        local saveHint = mk("TextLabel", {
            Parent = saveCard, Size = UDim2.new(1, 0, 0, 15), BackgroundTransparency = 1, LayoutOrder = 2,
            Text = "Theme, layout, open tab and every flag. Saves into " .. windowObj.ConfigFolder .. ".",
            Font = Enum.Font.Gotham, TextSize = 11, TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd
        })
        Theme:Register(saveHint, "TextColor3", "SubText")

        local nameFrame = mk("Frame", {
            Parent = saveCard, Size = UDim2.new(1, 0, 0, 30),
            BackgroundColor3 = Theme.Themes.Default.Container, BorderSizePixel = 0, LayoutOrder = 3
        })
        Theme:Register(nameFrame, "BackgroundColor3", "Container")
        mk("UICorner", {Parent = nameFrame, CornerRadius = UDim.new(0, 8)})
        Theme:Register(mk("UIStroke", {Parent = nameFrame, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.5}), "Color", "Border")
        mkIcon("file-text", nameFrame, 13, "SubText", {Position = UDim2.new(0, 10, 0.5, -7), ImageTransparency = 0.15})
        local nameBox = mk("TextBox", {
            Parent = nameFrame, Position = UDim2.new(0, 32, 0, 0), Size = UDim2.new(1, -42, 1, 0),
            BackgroundTransparency = 1, Text = "", Font = Enum.Font.GothamMedium, TextSize = 12,
            PlaceholderText = "Config name...", ClearTextOnFocus = false, TextXAlignment = Enum.TextXAlignment.Left
        })
        Theme:Register(nameBox, "TextColor3", "Text")

        local saveBtn = mk("TextButton", {
            Parent = saveCard, Size = UDim2.new(1, 0, 0, 30), LayoutOrder = 4,
            BackgroundColor3 = Theme.Themes.Default.Container, BorderSizePixel = 0, Text = "", AutoButtonColor = false
        })
        Theme:Register(saveBtn, "BackgroundColor3", "Container")
        local saveStroke = dressButton(saveBtn, "Save Config", "save", Theme.Themes.Default.Accent)
        hover(saveBtn, saveStroke, track)
        track(saveBtn.MouseButton1Click:Connect(function()
            if touchDragged() then return end
            local clean = cleanCfgName(nameBox.Text)
            if not clean then
                Library:Notify("Configs", "That name has nothing usable in it.", 3)
                return
            end
            if Library:SaveConfig(clean, windowObj.ConfigFolder, windowObj) then
                nameBox.Text = clean
                renderList()
            end
        end))

        addCardSeparator(scroll, 15)

        local listCard, listCardLayout, listHeader = makeCard(20, "folder", "Saved Configs", 140)
        local countLbl = mk("TextLabel", {
            Parent = listHeader, Position = UDim2.new(1, -140, 0, 0), Size = UDim2.new(0, 60, 1, 0),
            BackgroundTransparency = 1, Text = "", Font = Enum.Font.Gotham, TextSize = 11,
            TextXAlignment = Enum.TextXAlignment.Right, TextTruncate = Enum.TextTruncate.AtEnd
        })
        Theme:Register(countLbl, "TextColor3", "SubText")
        local refreshBtn = mk("TextButton", {
            Parent = listHeader, Position = UDim2.new(1, -76, 0, 0), Size = UDim2.new(0, 76, 1, 0),
            BackgroundColor3 = Theme.Themes.Default.Container, BorderSizePixel = 0, Text = "", AutoButtonColor = false
        })
        Theme:Register(refreshBtn, "BackgroundColor3", "Container")
        local refreshStroke = dressButton(refreshBtn, "Refresh", "rotate-cw", nil, 12)
        hover(refreshBtn, refreshStroke, track)
        track(refreshBtn.MouseButton1Click:Connect(function()
            if touchDragged() then return end
            local n = renderList()
            local folder = windowObj.ConfigFolder
            Library:Notify("Configs", n == 0 and ("Nothing saved in " .. folder .. ".") or (n .. (n == 1 and " file in " or " files in ") .. folder .. "."), 3)
        end))

        local autoHint = mk("TextLabel", {
            Parent = listCard, Size = UDim2.new(1, 0, 0, 30), BackgroundTransparency = 1, LayoutOrder = 2,
            Text = "Tap a config, then use the buttons under the list. An Auto config applies itself on the next start.",
            Font = Enum.Font.Gotham, TextSize = 11, TextXAlignment = Enum.TextXAlignment.Left,
            TextWrapped = true, TextYAlignment = Enum.TextYAlignment.Top
        })
        Theme:Register(autoHint, "TextColor3", "SubText")

        local listFrame = mk("ScrollingFrame", {
            Parent = listCard, Size = UDim2.new(1, 0, 0, 40), BackgroundTransparency = 0,
            ScrollBarThickness = 0, CanvasSize = UDim2.new(0, 0, 0, 0), BorderSizePixel = 0, LayoutOrder = 3
        })
        Theme:Register(listFrame, "BackgroundColor3", "Background")
        Theme:Register(listFrame, "ScrollBarImageColor3", "Accent")
        Library._AddEdgeFade(listFrame)
        mk("UICorner", {Parent = listFrame, CornerRadius = UDim.new(0, 8)})
        Theme:Register(mk("UIStroke", {Parent = listFrame, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.5}), "Color", "Border")
        mk("UIPadding", {Parent = listFrame, PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 4), PaddingLeft = UDim.new(0, 4), PaddingRight = UDim.new(0, 4)})
        local ROW_H, ROW_GAP = 36, 4
        mk("UIListLayout", {
            Parent = listFrame, SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, ROW_GAP)
        })

        -- one bar under the list instead of four controls squeezed into every
        -- row. the old 22px icons were usable with a mouse and not with a thumb
        local actionBox = mk("Frame", {
            Parent = listCard, Size = UDim2.new(1, 0, 0, 70), BackgroundTransparency = 1, LayoutOrder = 4
        })
        local loadAction = mk("TextButton", {
            Parent = actionBox, Size = UDim2.new(1, 0, 0, 32),
            BackgroundColor3 = Theme.Themes.Default.Container, BorderSizePixel = 0, Text = "", AutoButtonColor = false
        })
        Theme:Register(loadAction, "BackgroundColor3", "Container")
        local loadActionStroke = dressButton(loadAction, "Load Selected", "download", Theme.Themes.Default.Accent)
        hover(loadAction, loadActionStroke, track)

        local actRow = mk("Frame", {
            Parent = actionBox, Position = UDim2.new(0, 0, 0, 38), Size = UDim2.new(1, 0, 0, 32),
            BackgroundTransparency = 1
        })
        mk("UIListLayout", {
            Parent = actRow, SortOrder = Enum.SortOrder.LayoutOrder,
            FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 8)
        })
        local function actionSlot(order, text, iconName, tint)
            local btn = mk("TextButton", {
                Parent = actRow, Size = UDim2.new(1 / 3, -4, 1, 0), LayoutOrder = order,
                BackgroundColor3 = Theme.Themes.Default.Container, BorderSizePixel = 0, Text = "", AutoButtonColor = false
            })
            Theme:Register(btn, "BackgroundColor3", "Container")
            local stroke = dressButton(btn, text, iconName, tint, 12)
            hover(btn, stroke, track)
            return btn
        end
        local starAction = actionSlot(1, "Auto", "zap", nil)
        local renameAction = actionSlot(2, "Rename", "pencil", nil)
        local deleteAction = actionSlot(3, "Delete", "trash-2", DANGER)

        -- dressButton leaves exactly one TextLabel and one ImageLabel behind,
        -- so the label and glyph are reachable without extra plumbing
        local function partOf(btn, className)
            for _, d in ipairs(btn:GetDescendants()) do
                if d:IsA(className) then return d end
            end
            return nil
        end
        local function setActionEnabled(btn, on)
            btn.Active = on
            btn.BackgroundTransparency = on and 0 or 0.5
            local lbl = partOf(btn, "TextLabel")
            if lbl then lbl.TextTransparency = on and 0 or 0.5 end
            local ic = partOf(btn, "ImageLabel")
            if ic then ic.ImageTransparency = on and 0.1 or 0.55 end
        end
        local function setIcon(img, iconName)
            local spec = iconSpec(iconName)
            if not img or not spec then return end
            if type(spec) == "table" then
                img.Image = spec.Image
                img.ImageRectOffset = spec.Offset or Vector2.new(0, 0)
                img.ImageRectSize = spec.Size or Vector2.new(0, 0)
            else
                img.Image = spec
                img.ImageRectOffset = Vector2.new(0, 0)
                img.ImageRectSize = Vector2.new(0, 0)
            end
        end

        -- nothing is tappable until a row is: the buttons dim and swallow the
        -- click instead of acting on whatever the last selection happened to be
        syncActions = function()
            local on = selectedName ~= nil
            setActionEnabled(loadAction, on)
            setActionEnabled(starAction, on)
            setActionEnabled(renameAction, on)
            setActionEnabled(deleteAction, on)
            local starred = on and Library:GetAutoConfig(windowObj.ConfigFolder) == selectedName
            -- the label never changes: the glyph and its tint carry the state
            local ic = partOf(starAction, "ImageLabel")
            if ic then
                setIcon(ic, starred and "zap" or "zap-off")
                ic.ImageColor3 = starred and Theme.Themes.Default.Accent or Theme.Themes.Default.Text
            end
        end

        local function needSelection()
            if selectedName then return true end
            Library:Notify("Configs", "Tap a config in the list first.", 3)
            return false
        end

        track(loadAction.MouseButton1Click:Connect(function()
            if touchDragged() then return end
            if not needSelection() then return end
            local target = selectedName
            if Library:LoadConfig(target, windowObj.ConfigFolder, windowObj) then
                nameBox.Text = target
                renderList()
            end
        end))
        track(starAction.MouseButton1Click:Connect(function()
            if touchDragged() then return end
            if not needSelection() then return end
            local target = selectedName
            if Library:GetAutoConfig(windowObj.ConfigFolder) == target then
                Library:SetAutoConfig(nil, windowObj.ConfigFolder)
            else
                Library:SetAutoConfig(target, windowObj.ConfigFolder)
            end
            renderList()
        end))
        track(renameAction.MouseButton1Click:Connect(function()
            if touchDragged() then return end
            if not needSelection() then return end
            local target = selectedName
            Library:Prompt({
                Title = "Rename Config",
                Content = "New name for \"" .. target .. "\".",
                Icon = "pencil",
                Text = target,
                Placeholder = "Config name...",
                FieldIcon = "file-text",
                Confirm = "Rename",
                ConfirmIcon = "check",
                Cancel = "Cancel",
                OnConfirm = function(value)
                    local clean = cleanCfgName(value)
                    if not clean then
                        Library:Notify("Configs", "That name has nothing usable in it.", 3)
                        return
                    end
                    if clean == target then return end
                    if Library:RenameConfig(target, clean, windowObj.ConfigFolder) then
                        selectedName = clean
                        nameBox.Text = clean
                        renderList()
                    end
                end
            })
        end))
        track(deleteAction.MouseButton1Click:Connect(function()
            if touchDragged() then return end
            if not needSelection() then return end
            local target = selectedName
            Library:Confirm(
                "Delete Config?",
                "Removes \"" .. target .. "\" from " .. windowObj.ConfigFolder .. " for good.",
                function()
                    Library:DeleteConfig(target, windowObj.ConfigFolder)
                    if selectedName == target then selectedName = nil end
                    renderList()
                end,
                {Icon = "trash-2", Confirm = "Delete", ConfirmIcon = "trash-2", Danger = true}
            )
        end))
        syncActions()

        addCardSeparator(scroll, 25)

        local resetCard, resetLayout = makeCard(30, "rotate-cw", "Reset")
        local resetHint = mk("TextLabel", {
            Parent = resetCard, Size = UDim2.new(1, 0, 0, 15), BackgroundTransparency = 1, LayoutOrder = 2,
            Text = "Every toggle, slider, dropdown, input and keybind goes back to what it was created with.",
            Font = Enum.Font.Gotham, TextSize = 11, TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd
        })
        Theme:Register(resetHint, "TextColor3", "SubText")
        local resetBtn = mk("TextButton", {
            Parent = resetCard, Size = UDim2.new(1, 0, 0, 30), LayoutOrder = 3,
            BackgroundColor3 = Theme.Themes.Default.Container, BorderSizePixel = 0, Text = "", AutoButtonColor = false
        })
        Theme:Register(resetBtn, "BackgroundColor3", "Container")
        local resetStroke = dressButton(resetBtn, "Reset All Flags", "rotate-cw", DANGER)
        hover(resetBtn, resetStroke, track)
        track(resetBtn.MouseButton1Click:Connect(function()
            if touchDragged() then return end
            Library:ResetAll()
            Library:Notify("Configs", "Every flag is back on its default.", 3)
        end))

        RefreshConfigLayout = function()
            saveCard.Size = UDim2.new(1, -20, 0, saveLayout.AbsoluteContentSize.Y + 28)
            listCard.Size = UDim2.new(1, -20, 0, listCardLayout.AbsoluteContentSize.Y + 28)
            resetCard.Size = UDim2.new(1, -20, 0, resetLayout.AbsoluteContentSize.Y + 28)
            scroll.CanvasSize = UDim2.new(0, 0, 0, layout.AbsoluteContentSize.Y + 20)
        end

        renderList = function()
            clearRowConns()
            -- rows are TextButtons now: anything drawn goes, the layout stays
            for _, child in ipairs(listFrame:GetChildren()) do
                if child:IsA("GuiObject") then
                    child:Destroy()
                end
            end

            local names = Library:GetConfigs(windowObj.ConfigFolder)
            local folder = windowObj.ConfigFolder
            -- the selected file can vanish under us: another window, or the
            -- delete we just ran. nothing else would clear it
            if selectedName and not table.find(names, selectedName) then
                selectedName = nil
            end
            saveHint.Text = "Theme, layout, open tab and every flag. Saves into " .. folder .. "."
            countLbl.Text = #names == 0 and "none" or (#names == 1 and "1 file" or (#names .. " files"))

            if #names == 0 then
                local seenN = Library:GetConfigListingCount()
                local why
                if seenN > 0 then
                    why = folder .. " lists " .. seenN .. " entries, none ending in .cfg."
                elseif seenN == 0 then
                    why = folder .. " reads empty or this executor cannot list it."
                else
                    why = "The folder listing failed in this executor."
                end
                local none = mk("TextLabel", {
                    Parent = listFrame, Size = UDim2.new(1, -8, 0, 34), BackgroundTransparency = 1,
                    Text = "Nothing saved yet. " .. why, Font = Enum.Font.Gotham, TextSize = 11,
                    TextWrapped = true, TextXAlignment = Enum.TextXAlignment.Left
                })
                Theme:Register(none, "TextColor3", "SubText")
            end

            local autoName = Library:GetAutoConfig(windowObj.ConfigFolder)
            for i, name in ipairs(names) do
                local entryName = name
                local row = mk("TextButton", {
                    Parent = listFrame, Size = UDim2.new(1, -4, 0, ROW_H), BackgroundTransparency = 0,
                    BackgroundColor3 = Theme.Themes.Default.Container, BorderSizePixel = 0,
                    Text = "", AutoButtonColor = false, LayoutOrder = i
                })
                mk("UICorner", {Parent = row, CornerRadius = UDim.new(0, 8)})
                -- accent rail on the selected row, same colour the sliders use
                local rail = mk("Frame", {
                    Parent = row, Position = UDim2.new(0, 6, 0.5, -8), Size = UDim2.new(0, 3, 0, 16),
                    BackgroundColor3 = Theme.Themes.Default.Accent, BorderSizePixel = 0, Visible = false
                })
                Theme:Register(rail, "BackgroundColor3", "Accent")
                mk("UICorner", {Parent = rail, CornerRadius = UDim.new(1, 0)})
                local nameLbl = mk("TextLabel", {
                    Parent = row, Position = UDim2.new(0, 16, 0, 0), Size = UDim2.new(1, -46, 1, 0),
                    BackgroundTransparency = 1, Text = entryName, Font = Enum.Font.GothamMedium, TextSize = 13,
                    TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd
                })
                -- the zap reads at a glance without adding a button per row
                local autoIc = mkIcon("zap", row, 13, "Accent", {Position = UDim2.new(1, -26, 0.5, -7)})
                if autoIc then autoIc.Visible = autoName == entryName end

                local hovered = false
                local function paint()
                    local on = selectedName == entryName
                    Theme:Register(row, "BackgroundColor3", on and "Section" or "Container")
                    if hovered and not on then row.BackgroundColor3 = Theme.Themes.Default.Hover end
                    Theme:Register(nameLbl, "TextColor3", on and "Accent" or "Text")
                    nameLbl.Font = on and Enum.Font.GothamBold or Enum.Font.GothamMedium
                    rail.Visible = on
                end
                table.insert(rowPainters, paint)
                paint()

                trackRow(row.MouseEnter:Connect(function()
                    hovered = true
                    paint()
                end))
                trackRow(row.MouseLeave:Connect(function()
                    hovered = false
                    paint()
                end))
                -- tap selects, tap again clears, so a thumb never has to aim
                trackRow(row.MouseButton1Click:Connect(function()
                    if touchDragged() then return end
                    if selectedName == entryName then
                        selectedName = nil
                    else
                        selectedName = entryName
                    end
                    for _, p in ipairs(rowPainters) do p() end
                    syncActions()
                end))
            end

            -- arithmetic, not AbsoluteContentSize: this runs on the frame the tab
            -- is built, where the layout has not measured anything yet and a zero
            -- read would leave CanvasSize at 8 and every row clipped away
            local contentH
            if #names == 0 then
                contentH = 42
            else
                contentH = #names * ROW_H + (#names - 1) * ROW_GAP + 8
            end
            listFrame.Size = UDim2.new(1, 0, 0, math.clamp(contentH, 36, 188))
            listFrame.CanvasSize = UDim2.new(0, 0, 0, contentH)
            syncActions()
            RefreshConfigLayout()
            task.defer(RefreshConfigLayout)
            return #names
        end

        tabObj.RefreshLayout = RefreshConfigLayout
        tabObj.ContentRoot = canvasGroup
        tabObj.ContentLayout = layout

        renderList()
        task.delay(0.5, RefreshConfigLayout)
    end
    
    -- key gate, only made when options.KeySystem is set. sits over the window
    -- until a key goes through, the script sits behind `while not
    -- getgenv().SCRIPT_KEY do task.wait(0.1) end` til then
    local gateOverlay, gateCard, gateStroke = nil, nil, nil
    local gateOldDisplay = nil
    local gatePlayOutro = nil

    local function closeGate()
        if not gateOverlay then return end
        local ov = gateOverlay
        local cd = gateCard
        local gs = gateStroke
        gateOverlay, gateCard, gateStroke = nil, nil, nil
        local gateShadow = ov:FindFirstChild("GateShadow")
        local gateShadowImg = gateShadow and gateShadow:FindFirstChild("Shadow")
        local playOutro = gatePlayOutro
        gatePlayOutro = nil
        if playOutro then
            playOutro(ov, cd, gs, gateShadowImg)
        else
            ov.Visible = false
            tween(ov, {BackgroundTransparency = 1}, 0.3)
            if cd then
                tween(cd, {GroupTransparency = 1}, 0.25)
            end
            if gs then
                tween(gs, {Transparency = 1}, 0.25)
            end
            if gateShadowImg then
                tween(gateShadowImg, {ImageTransparency = 1}, 0.25)
            end
            task.delay(0.3, function()
                if ov.Parent then ov:Destroy() end
            end)
        end

        -- hand input back to the game and unlock the window shortcuts
        gateActive = false
        pcall(function()
            ContextActionService:UnbindAction(GATE_BLOCK_ACTION)
            ContextActionService:UnbindAction(GATE_BLOCK_KEYS)
        end)
        if gateOldDisplay ~= nil then
            gui.DisplayOrder = gateOldDisplay
            gateOldDisplay = nil
        end

        -- gate is gone, bring the hub back unless the caller is handing off
        -- straight to another script and wants only its own toast to show
        if fab then fab.Visible = true end
        if not Library.HideHubOnGateClose
            and not windowObj.Minimized and not windowObj.Hidden then
            canvasGroup.Visible = true
            shadowFrame.Visible = true
            tween(canvasGroup, {GroupTransparency = windowObj.UserOpacity}, 0.3)
            dragBar.Visible = true
        end
    end

    local function buildKeyGate(keyOpts)
        local apiList = keyOpts.API or {}
        local saveKey = keyOpts.SaveKey ~= false
        -- sayGate is used by the rows below, so declare it first
        local sayGate = nil
        local gateTitle = keyOpts.Title or title
        local gateDiscord = keyOpts.Discord or "https://discord.com/users/619377179318288384"

        -- only lists services that are actually registered
        local validApi = {}
        for _, entry in ipairs(apiList) do
            if Library.Services[entry.Type] then
                table.insert(validApi, entry)
            end
        end

        -- everything here matches the window/theme styling in the rest of the
        -- lib: Background card, Section blocks, 32px buttons with 6px corners
        -- clean key card: title, note, key box and one row of actions. no
        -- topbar or sections, this is the first thing someone sees.
        local GATE_W = 400
        local GATE_H = 196
        local PAD = 20
        local INTRO = true
        local INTRO_SIZE = 76
        local INTRO_HOLD = 1
        local INTRO_TIME = 0.65

        -- only the key card is visible until a key passes
        canvasGroup.Visible = false
        shadowFrame.Visible = false
        dragBar.Visible = false
        if fab then fab.Visible = false end

        local overlay = mk("Frame", {
            Parent = gui,
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundColor3 = Color3.new(0, 0, 0),
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Active = true,
            ZIndex = 60
        })
        gateOverlay = overlay
        track(overlay)

        local shadowHolder = mk("Frame", {
            Name = "GateShadow",
            Parent = overlay,
            Size = UDim2.new(0, GATE_W, 0, GATE_H),
            Position = UDim2.new(0.5, 0, 0.5, 10),
            AnchorPoint = Vector2.new(0.5, 0.5),
            BackgroundTransparency = 1
        })
        local shadowImg = addShadow(shadowHolder, 0.5, 20)
        shadowImg.ImageTransparency = 1

        local card = mk("CanvasGroup", {
            Parent = overlay,
            Size = UDim2.new(0, GATE_W, 0, GATE_H),
            Position = UDim2.new(0.5, 0, 0.5, 10),
            AnchorPoint = Vector2.new(0.5, 0.5),
            BackgroundColor3 = Theme.Themes.Default.Background,
            BorderSizePixel = 0,
            GroupTransparency = 1,
            ClipsDescendants = true
        })
        gateCard = card
        Library.GateCard = card
        Theme:Register(card, "BackgroundColor3", "Background")
        mk("UICorner", { Parent = card, CornerRadius = UDim.new(0, 16) })
        local cardStroke = mk("UIStroke", { Parent = card, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.5 })
        Theme:Register(cardStroke, "Color", "Border")
        gateStroke = cardStroke

        -- body fades in after the square intro; the intro square is a sibling
        -- so it can sit above the body while the card expands
        local gateBody = mk("CanvasGroup", {
            Parent = card,
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundTransparency = 1,
            GroupTransparency = 1,
            Visible = not INTRO
        })
        local introBox = mk("Frame", {
            Parent = card,
            Size = UDim2.new(0, INTRO_SIZE, 0, INTRO_SIZE),
            Position = UDim2.new(0.5, 0, 0.5, 0),
            AnchorPoint = Vector2.new(0.5, 0.5),
            BackgroundColor3 = Theme.Themes.Default.Background,
            BackgroundTransparency = 0,
            BorderSizePixel = 0,
            Visible = INTRO,
            ZIndex = 70
        })
        Theme:Register(introBox, "BackgroundColor3", "Background")
        mk("UICorner", {Parent = introBox, CornerRadius = UDim.new(0, 16)})
        local introGlyph = mkIcon("key", introBox, 28, "Accent", {
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.new(0.5, 0, 0.5, 0),
            ImageTransparency = 1,
            ZIndex = 71
        })

        -- outro mirrors the intro: body fades out, glyph returns, card shrinks
        -- back into the square, then everything dissolves. no confetti.
        gatePlayOutro = function(ov, cd, gs, shadowImg)
            task.spawn(function()
                tween(gateBody, {GroupTransparency = 1}, 0.2)
                task.wait(0.2)
                gateBody.Visible = false
                introBox.Visible = true
                introBox.BackgroundTransparency = 0
                if introGlyph then
                    introGlyph.Position = UDim2.new(0.5, 0, 0.5, 0)
                    introGlyph.Size = UDim2.new(0, 28, 0, 28)
                    tween(introGlyph, {ImageTransparency = 0}, 0.35)
                end
                if gs then tween(gs, {Transparency = 0.55}, 0.4) end
                if cd then
                    tween(cd, {
                        Size = UDim2.new(0, INTRO_SIZE, 0, INTRO_SIZE)
                    }, 0.65, Enum.EasingStyle.Quart, Enum.EasingDirection.InOut)
                end
                task.wait(0.7)
                if cd then tween(cd, {GroupTransparency = 1}, 0.35) end
                if gs then tween(gs, {Transparency = 1}, 0.35) end
                if shadowImg then tween(shadowImg, {ImageTransparency = 1}, 0.35) end
                if introGlyph then tween(introGlyph, {ImageTransparency = 1}, 0.35) end
                tween(ov, {BackgroundTransparency = 1}, 0.35)
                task.wait(0.4)
                if ov.Parent then ov:Destroy() end
            end)
        end

        -- ---- title + note ----
        local titleLbl = mk("TextLabel", {
            Parent = gateBody,
            Size = UDim2.new(1, -PAD * 2 - 96, 0, 24),
            Position = UDim2.new(0, PAD, 0, 22),
            BackgroundTransparency = 1,
            Text = gateTitle,
            Font = Enum.Font.GothamBold,
            TextSize = 18,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd
        })
        Theme:Register(titleLbl, "TextColor3", "Text")

        -- discord copy sitting on the header line, same row as the title
        local discordBtn = mk("TextButton", {
            Parent = gateBody,
            AnchorPoint = Vector2.new(1, 0.5),
            Position = UDim2.new(1, -PAD, 0, 34),
            Size = UDim2.new(0, 88, 0, 24),
            BackgroundColor3 = Theme.Themes.Default.Section,
            BorderSizePixel = 0,
            Text = "",
            AutoButtonColor = false
        })
        Theme:Register(discordBtn, "BackgroundColor3", "Section")
        mk("UICorner", { Parent = discordBtn, CornerRadius = UDim.new(0, 7) })
        -- icon and text are siblings in a layout row, no glyph sitting on a label
        local discordRow = mk("Frame", {
            Parent = discordBtn,
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundTransparency = 1
        })
        mk("UIListLayout", {
            Parent = discordRow,
            FillDirection = Enum.FillDirection.Horizontal,
            VerticalAlignment = Enum.VerticalAlignment.Center,
            HorizontalAlignment = Enum.HorizontalAlignment.Center,
            Padding = UDim.new(0, 8)
        })
        mk("UIPadding", {
            Parent = discordRow,
            PaddingLeft = UDim.new(0, 8),
            PaddingRight = UDim.new(0, 8)
        })
        mkIcon("discord", discordRow, 13, "SubText", {
            LayoutOrder = 1,
            ImageTransparency = 0.15
        })
        local discordLbl = mk("TextLabel", {
            Parent = discordRow,
            Size = UDim2.new(0, 52, 1, 0),
            BackgroundTransparency = 1,
            Text = "Discord",
            Font = Enum.Font.GothamMedium,
            TextSize = 12,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd,
            LayoutOrder = 2
        })
        Theme:Register(discordLbl, "TextColor3", "SubText")
        local discordStroke = mk("UIStroke", { Parent = discordBtn, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.5 })
        Theme:Register(discordStroke, "Color", "Border")
        track(discordBtn.MouseEnter:Connect(function()
            discordLbl.TextColor3 = Theme.Themes.Default.Text
            tween(discordStroke, {Transparency = 0}, 0.15)
        end))
        track(discordBtn.MouseLeave:Connect(function()
            discordLbl.TextColor3 = Theme.Themes.Default.SubText
            tween(discordStroke, {Transparency = 0.5}, 0.15)
        end))
        track(discordBtn.MouseButton1Click:Connect(function()
            if copyToClipboard(gateDiscord) then
                discordLbl.Text = "Copied!"
            else
                discordLbl.Text = "@wtf_renn"
            end
            task.delay(1.5, function()
                if discordLbl and discordLbl.Parent then
                    discordLbl.Text = "Discord"
                end
            end)
        end))

        local note = mk("TextLabel", {
            Parent = gateBody,
            Size = UDim2.new(1, -PAD * 2, 0, 18),
            Position = UDim2.new(0, PAD, 0, 54),
            BackgroundTransparency = 1,
            Text = keyOpts.Note or "Enter your key to continue.",
            Font = Enum.Font.GothamMedium,
            TextSize = 13,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextWrapped = true
        })
        Theme:Register(note, "TextColor3", "SubText")

        -- ---- key box: same shell as the library's Input element ----
        local boxShell = mk("Frame", {
            Parent = gateBody,
            Size = UDim2.new(1, -PAD * 2, 0, 40),
            Position = UDim2.new(0, PAD, 0, 86),
            BackgroundColor3 = Theme.Themes.Default.Container,
            BorderSizePixel = 0
        })
        Theme:Register(boxShell, "BackgroundColor3", "Container")
        mk("UICorner", { Parent = boxShell, CornerRadius = UDim.new(0, 8) })
        local boxStroke = mk("UIStroke", { Parent = boxShell, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.5 })
        Theme:Register(boxStroke, "Color", "Border")
        mk("UIPadding", {
            Parent = boxShell,
            PaddingLeft = UDim.new(0, 11),
            PaddingRight = UDim.new(0, 8)
        })

        -- icon and textbox are siblings, so the glyph can never sit on the text
        local boxRow = mk("Frame", {
            Parent = boxShell,
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundTransparency = 1
        })
        mk("UIListLayout", {
            Parent = boxRow,
            FillDirection = Enum.FillDirection.Horizontal,
            VerticalAlignment = Enum.VerticalAlignment.Center,
            Padding = UDim.new(0, 8)
        })
        mkIcon("key", boxRow, 14, "SubText", {
            LayoutOrder = 1,
            ImageTransparency = 0.35
        })
        local box = mk("TextBox", {
            Parent = boxRow,
            Size = UDim2.new(1, -22, 1, 0),
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Text = "",
            PlaceholderText = "Enter Key",
            PlaceholderColor3 = Theme.Themes.Default.SubText:Lerp(Theme.Themes.Default.Background, 0.4),
            TextSize = 11,
            TextColor3 = Theme.Themes.Default.Text,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ClearTextOnFocus = false,
            LayoutOrder = 2
        })
        Theme:Register(box, "TextColor3", "Text")

        -- focus just tightens the neutral border, same as every other input
        track(box.Focused:Connect(function()
            tween(boxStroke, {Transparency = 0.2}, 0.15)
        end))
        track(box.FocusLost:Connect(function()
            tween(boxStroke, {Transparency = 0.5}, 0.2)
        end))

        local status = mk("TextLabel", {
            Parent = gateBody,
            Size = UDim2.new(1, -PAD * 2, 0, 16),
            Position = UDim2.new(0, PAD, 0, 132),
            BackgroundTransparency = 1,
            Text = "",
            Font = Enum.Font.GothamMedium,
            TextSize = 12,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextTruncate = Enum.TextTruncate.AtEnd,
            Visible = false
        })
        Theme:Register(status, "TextColor3", "SubText")

        sayGate = function(text, tone)
            if not status or not status.Parent then return end
            text = tostring(text or "")
            status.Text = text
            status.Visible = text ~= ""
            status.TextColor3 = tone == "Bad" and Color3.fromRGB(255, 99, 99)
                or (tone == "Accent" and Theme.Themes.Default.Accent or Theme.Themes.Default.SubText)
            status.TextTransparency = 1
            tween(status, {TextTransparency = 0}, 0.2)
        end

        -- ---- action row ----
        local btnRow = mk("Frame", {
            Parent = gateBody,
            Size = UDim2.new(1, -PAD * 2, 0, 36),
            Position = UDim2.new(0, PAD, 0, 150),
            BackgroundTransparency = 1
        })
        mk("UIListLayout", {
            Parent = btnRow,
            SortOrder = Enum.SortOrder.LayoutOrder,
            Padding = UDim.new(0, 8),
            FillDirection = Enum.FillDirection.Horizontal,
            HorizontalAlignment = Enum.HorizontalAlignment.Left
        })

        local function makeGateBtn(text, width, variant, order, iconName)
            local accentBtn = variant == "Accent"
            local base = accentBtn and Theme.Themes.Default.Accent or Theme.Themes.Default.Section
            local b = mk("TextButton", {
                Parent = btnRow,
                Size = UDim2.new(0, width, 1, 0),
                BackgroundColor3 = base,
                BorderSizePixel = 0,
                Text = "",
                AutoButtonColor = false,
                LayoutOrder = order
            })
            local row = mk("Frame", {
                Parent = b,
                Size = UDim2.new(1, 0, 1, 0),
                BackgroundTransparency = 1
            })
            mk("UIListLayout", {
                Parent = row,
                FillDirection = Enum.FillDirection.Horizontal,
                VerticalAlignment = Enum.VerticalAlignment.Center,
                HorizontalAlignment = Enum.HorizontalAlignment.Center,
                Padding = UDim.new(0, 7)
            })
            mk("UIPadding", {
                Parent = row,
                PaddingLeft = UDim.new(0, 10),
                PaddingRight = UDim.new(0, 10)
            })
            local gateIcon = mkIcon(iconName, row, 15, accentBtn and nil or "SubText", {
                LayoutOrder = 1,
                ImageTransparency = accentBtn and 0 or 0.1
            })
            -- on the accent button the glyph must read against the blue, not
            -- vanish into it
            if accentBtn and gateIcon then
                pinIconColor(gateIcon, Theme.Themes.Default.Background)
            end
            local label = mk("TextLabel", {
                Parent = row,
                Size = UDim2.new(0, width - 42, 1, 0),
                BackgroundTransparency = 1,
                Text = text,
                Font = Enum.Font.GothamMedium,
                TextSize = 13,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextTruncate = Enum.TextTruncate.AtEnd,
                LayoutOrder = 2
            })
            Theme:Register(label, "TextColor3", accentBtn and "Background" or "Text")
            if accentBtn then
                Theme:Register(b, "BackgroundColor3", "Accent")
            else
                Theme:Register(b, "BackgroundColor3", "Section")
            end
            mk("UICorner", { Parent = b, CornerRadius = UDim.new(0, 10) })
            local function cols()
                local t = Theme.Themes.Default
                if accentBtn then
                    return t.Accent, t.Accent:Lerp(Color3.new(1, 1, 1), 0.15), t.Accent:Lerp(Color3.new(0, 0, 0), 0.15)
                end
                return t.Section, t.Hover, t.Click
            end
            track(b.MouseEnter:Connect(function()
                local _, hover = cols()
                tween(b, {BackgroundColor3 = hover}, 0.15)
            end))
            track(b.MouseLeave:Connect(function()
                local baseCol = cols()
                tween(b, {BackgroundColor3 = baseCol}, 0.15)
            end))
            track(b.MouseButton1Down:Connect(function()
                local _, _, click = cols()
                tween(b, {BackgroundColor3 = click}, 0.1)
            end))
            track(b.MouseButton1Up:Connect(function()
                local _, hover = cols()
                tween(b, {BackgroundColor3 = hover}, 0.1)
            end))
            return b, label
        end

        -- 112 + 120 + 112 + 2*8 gaps = 360, exactly the card's inner width
        local exitBtn = makeGateBtn("Exit", 112, "Default", 1, "logout")
        local getBtn, getLbl = makeGateBtn("Get key", 120, "Default", 2, "copy")
        local checkBtn, checkLbl = makeGateBtn("Submit", 112, "Accent", 3, "arrowRight")

        track(exitBtn.MouseButton1Click:Connect(function()
            -- play the outro first, then tear everything down. the loader still
            -- waits on its key so nothing below the gate runs
            closeGate()
            task.delay(1.8, function()
                Library:Unload()
            end)
        end))

        local getChevron = nil
        if #validApi > 1 then
            -- leave room on the right for the picker chevron
            getLbl.Size = UDim2.new(0, 58, 1, 0)
            getChevron = mkIcon("chevronDown", getBtn, 12, "SubText", {
                AnchorPoint = Vector2.new(1, 0.5),
                Position = UDim2.new(1, -10, 0.5, 0)
            })
        end

        local saveToggleOn = saveKey

        -- copy the key link for one api service
        local function copyService(entry)
            local svc = Library.Services[entry.Type]
            if not svc then return false end
            local made, inst = pcall(function()
                return svc.New()
            end)
            if made and type(inst) == "table" and type(inst.Copy) == "function" then
                local ok, link = pcall(function()
                    return inst.Copy()
                end)
                if ok and link then
                    sayGate("Key link copied to clipboard.", "Accent")
                    return true
                end
            end
            sayGate("Cant reach that right now.", "Bad")
            return false
        end

        -- picker sits above the get key button, parented to the overlay so the
        -- card's ClipsDescendants doesnt cut it off
        local dropPanel, dropOpen = nil, false
        if #validApi > 1 then
            local dropH = #validApi * 26 + 8
            dropPanel = mk("Frame", {
                Parent = overlay,
                Size = UDim2.new(0, 132, 0, dropH),
                BackgroundColor3 = Theme.Themes.Default.Background,
                BorderSizePixel = 0,
                Visible = false,
                ZIndex = 62
            })
            Theme:Register(dropPanel, "BackgroundColor3", "Background")
            mk("UICorner", { Parent = dropPanel, CornerRadius = UDim.new(0, 10) })
            Theme:Register(mk("UIStroke", {
                Parent = dropPanel,
                Thickness = 1,
                Color = Theme.Themes.Default.Border,
                Transparency = 0.5
            }), "Color", "Border")
            mk("UIPadding", {
                Parent = dropPanel,
                PaddingTop = UDim.new(0, 4),
                PaddingBottom = UDim.new(0, 4),
                PaddingLeft = UDim.new(0, 4),
                PaddingRight = UDim.new(0, 4)
            })
            mk("UIListLayout", {
                Parent = dropPanel,
                SortOrder = Enum.SortOrder.LayoutOrder,
                Padding = UDim.new(0, 2)
            })

            for i, entry in ipairs(validApi) do
                local svc = Library.Services[entry.Type]
                local row = mk("TextButton", {
                    Parent = dropPanel,
                    Size = UDim2.new(1, 0, 0, 26),
                    BackgroundTransparency = 1,
                    Text = " " .. (entry.Title or svc.Name or "Service"),
                    Font = Enum.Font.GothamMedium,
                    TextSize = 13,
                    TextXAlignment = Enum.TextXAlignment.Left,
                    TextTruncate = Enum.TextTruncate.AtEnd,
                    AutoButtonColor = false,
                    LayoutOrder = i
                })
                mk("UICorner", { Parent = row, CornerRadius = UDim.new(0, 8) })
                Theme:Register(row, "TextColor3", "SubText")
                track(row.MouseEnter:Connect(function()
                    row.TextColor3 = Theme.Themes.Default.Text
                    tween(row, {BackgroundColor3 = Theme.Themes.Default.Hover, BackgroundTransparency = 0}, 0.15)
                end))
                track(row.MouseLeave:Connect(function()
                    row.TextColor3 = Theme.Themes.Default.SubText
                    tween(row, {BackgroundTransparency = 1}, 0.15)
                end))
                track(row.MouseButton1Click:Connect(function()
                    copyService(entry)
                    dropOpen = false
                    dropPanel.Visible = false
                    if getChevron then
                        tween(getChevron, {Rotation = 0}, 0.2)
                    end
                end))
            end

            track(getBtn.MouseButton1Click:Connect(function()
                dropOpen = not dropOpen
                if dropOpen then
                    local ax = getBtn.AbsolutePosition.X - overlay.AbsolutePosition.X
                    local ay = getBtn.AbsolutePosition.Y - overlay.AbsolutePosition.Y - dropH - 8
                    dropPanel.Position = UDim2.new(0, ax, 0, ay)
                end
                dropPanel.Visible = dropOpen
                if getChevron then
                    tween(getChevron, {Rotation = dropOpen and 180 or 0}, 0.2, Enum.EasingStyle.Quint)
                end
            end))
        elseif #validApi == 1 then
            track(getBtn.MouseButton1Click:Connect(function()
                copyService(validApi[1])
            end))
        end



        local checking = false

        local function verifyKey(key)
            if checking then return end
            key = tostring(key or ""):gsub("%s", "")
            if key == "" then
                sayGate("Put a key in first.", "Bad")
                return
            end

            if #validApi == 0 then
                sayGate("No key service registered.", "Bad")
                return
            end

            checking = true
            checkLbl.Text = "Checking..."
            sayGate("Talking to the key server...", "SubText")

            -- verification can block on http so keep it off the ui thread,
            -- and try every registered service like windui does
            task.spawn(function()
                local passed, msg = false, nil
                local reached = false

                for _, entry in ipairs(validApi) do
                    local def = Library.Services[entry.Type]
                    if def then
                        local ok, made = pcall(function()
                            return def.New()
                        end)
                        if ok and type(made) == "table" and type(made.Verify) == "function" then
                            reached = true
                            local called, res, resMsg = pcall(function()
                                return made.Verify(key)
                            end)
                            if called then
                                passed, msg = res, resMsg
                            else
                                msg = tostring(res)
                            end
                            if passed then break end
                        end
                    end
                end

                checking = false
                if checkBtn.Parent then
                    checkLbl.Text = "Submit"
                end

                if not reached then
                    sayGate("That key service is broken.", "Bad")
                elseif passed then
                    if saveToggleOn then
                        writeKey(key)
                    end
                    -- play the outro on success too; the hub stays hidden while
                    -- the gate card folds away, so only the gate is visible
                    closeGate()
                    if not Library.SkipGateNotif then
                        notifs:Notify("Access Granted", msg or "Key valid.", 3)
                    end
                else
                    sayGate(msg or "Invalid key.", "Bad")
                end
            end)
        end

        track(checkBtn.MouseButton1Click:Connect(function()
            if checking then return end
            verifyKey(box.Text)
        end))
        track(box.FocusLost:Connect(function(enterPressed)
            if enterPressed then verifyKey(box.Text) end
        end))

        -- already saved one, fill it in and go
        local cached = readKey()
        if cached then
            box.Text = cached
            task.delay(0.3, function()
                verifyKey(cached)
            end)
        end

        -- gate sits on top, but the player keeps control of their character
        gateActive = true
        gateOldDisplay = gui.DisplayOrder
        -- fixed band, never int-max: the modal sits at +7000 above the
        -- gate, so a stale max order can no longer bury dialogs
        gui.DisplayOrder = RUI_ORDER_BASE + 6000

        -- hide the drag bar and fab while the gate is up, they live above everything
        dragBar.Visible = false
        if fab then fab.Visible = false end

        tween(overlay, {BackgroundTransparency = 0.5}, 0.5, Enum.EasingStyle.Sine)
        tween(card, {GroupTransparency = 0, Position = UDim2.new(0.5, 0, 0.5, 0)}, 0.4, Enum.EasingStyle.Quint)
        tween(shadowHolder, {Position = UDim2.new(0.5, 0, 0.5, 0)}, 0.7, Enum.EasingStyle.Quint)
        tween(shadowImg, {ImageTransparency = 0.5}, 0.7, Enum.EasingStyle.Quint)

        if INTRO then
            -- square breathes, then the card opens while the body and glyph
            -- cross-fade together instead of one after another
            card.Size = UDim2.new(0, INTRO_SIZE - 14, 0, INTRO_SIZE - 14)
            cardStroke.Transparency = 1 -- its blue corners peeked out behind the square
            task.spawn(function()
                tween(card, {Size = UDim2.new(0, INTRO_SIZE, 0, INTRO_SIZE)}, 0.4, Enum.EasingStyle.Back)
                tween(introGlyph, {ImageTransparency = 0}, 0.4, Enum.EasingStyle.Sine)
                tween(introBox, {Size = UDim2.new(0, INTRO_SIZE + 8, 0, INTRO_SIZE + 8)}, 0.45, Enum.EasingStyle.Sine)
                task.wait(0.22)
                tween(introBox, {Size = UDim2.new(0, INTRO_SIZE, 0, INTRO_SIZE)}, 0.4, Enum.EasingStyle.Sine)
                task.wait(INTRO_HOLD)

                gateBody.Visible = true
                tween(card, {Size = UDim2.new(0, GATE_W, 0, GATE_H)}, INTRO_TIME, Enum.EasingStyle.Quint)
                tween(gateBody, {GroupTransparency = 0}, INTRO_TIME + 0.1, Enum.EasingStyle.Quint)
                tween(introBox, {BackgroundTransparency = 1}, 0.55, Enum.EasingStyle.Quint)
                tween(cardStroke, {Transparency = 0.5}, INTRO_TIME, Enum.EasingStyle.Quint)
                if introGlyph then
                    tween(introGlyph, {
                        Size = UDim2.new(0, 14, 0, 14),
                        Position = UDim2.new(0.5, 0, 0.1, 0),
                        ImageTransparency = 1
                    }, 0.55, Enum.EasingStyle.Quint)
                end
                -- keep the square for the outro, just hide it while the card is open
                task.delay(0.9, function()
                    introBox.Visible = false
                end)
            end)
        else
            gateBody.Visible = true
            gateBody.GroupTransparency = 0
            introBox.Visible = false
        end
    end

    -- home is pinned to the very top, servers/customize/config/settings/about to
    -- the very bottom, user tabs land in between (nextOrder starts at 10)
    local homeTab = windowObj:CreateTab("Home", 1, BuildHomeTab, "home")
    local serversTab = windowObj:CreateTab("Servers", 100, BuildServersTab, "server")

    -- dynamic island: small floating watermark at the top of the screen.
    -- collapsed it is the mark + name + fps; hover or click expands it into
    -- a compact live stats card. toggle in Settings > General, persisted
    -- in RUI/ui.cfg. kept deliberately small so it never eats the view
    local islandUi = { on = savedUi.Island ~= false, expanded = false, pinned = false, hover = false, start = os.clock(), fpsFrames = 0, fpsAcc = 0 }
    -- own ScreenGui that ignores the topbar inset: y=0 is the real screen
    -- top. the main gui keeps its inset so the window position is untouched
    islandUi.Gui = mk("ScreenGui", {
        Name = "RUI_Island",
        Parent = GetHui(),
        ResetOnSpawn = false,
        IgnoreGuiInset = true,
        DisplayOrder = RUI_ORDER_BASE + 300,
        ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
        Enabled = islandUi.on,
    })
    ProtectGui(islandUi.Gui)
    track(islandUi.Gui)
    -- TextButton, not Frame: the engine draws the hand cursor on hover
    -- for free. AutoButtonColor off so it keeps our own styling
    islandUi.Frame = mk("TextButton", {
        Parent = islandUi.Gui,
        AnchorPoint = Vector2.new(0.5, 0),
        Position = UDim2.new(0.5, 0, 0, 6),
        Size = UDim2.new(0, 150, 0, 26),
        BackgroundColor3 = Theme.Themes.Default.Section,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        Text = "",
        AutoButtonColor = false,
        ZIndex = 500,
        Visible = islandUi.on,
    })
    Theme:Register(islandUi.Frame, "BackgroundColor3", "Section")
    -- explicit offset radius, not (1,0): a relative corner tracks the
    -- height, so the growing pill ballooned into a capsule before the
    -- squircle kicked in. fixed radius morphs directly instead
    local islandCorner = mk("UICorner", {Parent = islandUi.Frame, CornerRadius = UDim.new(0, 13)})
    local islandStroke = mk("UIStroke", {Parent = islandUi.Frame, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.35})
    Theme:Register(islandStroke, "Color", "Border")
    local islandRow = mk("Frame", {
        Parent = islandUi.Frame,
        Position = UDim2.new(0, 10, 0, 0),
        Size = UDim2.new(1, -20, 0, 26),
        BackgroundTransparency = 1,
        ZIndex = 501,
    })
    -- left group (mark + name) and right group (fps): always opposite ends
    -- hugs its content: width never changes with the pill, so the title
    -- cannot re-layout (shrink/expand) during the transition
    local islandLeft = mk("Frame", {
        Parent = islandRow,
        Size = UDim2.new(0, 0, 1, 0),
        AutomaticSize = Enum.AutomaticSize.X,
        BackgroundTransparency = 1,
    })
    mk("UIListLayout", {
        Parent = islandLeft,
        FillDirection = Enum.FillDirection.Horizontal,
        VerticalAlignment = Enum.VerticalAlignment.Center,
        Padding = UDim.new(0, 8),
    })
    local islandMark = mk("ImageLabel", {
        Parent = islandLeft,
        Size = UDim2.new(0, 22, 0, 22),
        BackgroundTransparency = 1,
        Image = "rbxassetid://135129405125661",
        ScaleType = Enum.ScaleType.Fit,
        LayoutOrder = 1,
    })
    Theme:Register(mk("TextLabel", {
        Parent = islandLeft,
        Size = UDim2.new(0, 0, 1, 0),
        AutomaticSize = Enum.AutomaticSize.X,
        BackgroundTransparency = 1,
        Text = "FinWare Hub",
        Font = Enum.Font.GothamBold,
        TextSize = 11,
        LayoutOrder = 2,
    }), "TextColor3", "Text")
    islandUi.Fps = mk("TextLabel", {
        Parent = islandRow,
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, 0, 0.5, 0),
        Size = UDim2.new(0, 34, 1, 0),
        BackgroundTransparency = 1,
        Text = "--",
        Font = Enum.Font.GothamBold,
        TextSize = 10,
        TextXAlignment = Enum.TextXAlignment.Right,
    })
    Theme:Register(islandUi.Fps, "TextColor3", "Accent")
    islandUi.Details = mk("CanvasGroup", {
        Parent = islandUi.Frame,
        Position = UDim2.new(0, 12, 0, 30),
        Size = UDim2.new(1, -24, 0, 132),
        BackgroundTransparency = 1,
        GroupTransparency = 1,
        ZIndex = 501,
    })
    -- identity row: avatar, display name, handle + executor, uptime chip
    islandUi.ExecName = "Executor"
    pcall(function()
        local okE, n = pcall(identifyexecutor)
        if okE and type(n) == "string" and n ~= "" then islandUi.ExecName = n end
    end)
    islandUi.Avatar = mk("ImageLabel", {
        Parent = islandUi.Details,
        Size = UDim2.new(0, 26, 0, 26),
        BackgroundTransparency = 1,
        Image = "rbxasset://textures/ui/GuiImagePlaceholder.png",
    })
    mk("UICorner", {Parent = islandUi.Avatar, CornerRadius = UDim.new(1, 0)})
    task.spawn(function()
        local ok, content = pcall(function()
            return Players:GetUserThumbnailAsync(LocalPlayer.UserId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size100x100)
        end)
        if ok and content and islandUi.Avatar.Parent then islandUi.Avatar.Image = content end
    end)
    Theme:Register(mk("TextLabel", {
        Parent = islandUi.Details,
        Position = UDim2.new(0, 34, 0, 0),
        Size = UDim2.new(1, -100, 0, 14),
        BackgroundTransparency = 1,
        Text = LocalPlayer.DisplayName,
        Font = Enum.Font.GothamBold,
        TextSize = 11,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }), "TextColor3", "Text")
    Theme:Register(mk("TextLabel", {
        Parent = islandUi.Details,
        Position = UDim2.new(0, 34, 0, 13),
        Size = UDim2.new(1, -100, 0, 12),
        BackgroundTransparency = 1,
        Text = "@" .. LocalPlayer.Name .. " | " .. islandUi.ExecName,
        Font = Enum.Font.GothamMedium,
        TextSize = 9,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextTruncate = Enum.TextTruncate.AtEnd,
    }), "TextColor3", "SubText")
    islandUi.UpChip = mk("Frame", {
        Parent = islandUi.Details,
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, 0, 0, 0),
        Size = UDim2.new(0, 0, 0, 20),
        AutomaticSize = Enum.AutomaticSize.X,
        BackgroundColor3 = Theme.Themes.Default.Container,
    })
    Theme:Register(islandUi.UpChip, "BackgroundColor3", "Container")
    mk("UICorner", {Parent = islandUi.UpChip, CornerRadius = UDim.new(0, 5)})
    mk("UIPadding", {Parent = islandUi.UpChip, PaddingLeft = UDim.new(0, 8), PaddingRight = UDim.new(0, 8)})
    islandUi.Up = mk("TextLabel", {
        Parent = islandUi.UpChip,
        Size = UDim2.new(0, 0, 1, 0),
        AutomaticSize = Enum.AutomaticSize.X,
        BackgroundTransparency = 1,
        Text = "0:00",
        Font = Enum.Font.Code,
        TextSize = 9,
    })
    Theme:Register(islandUi.Up, "TextColor3", "SubText")
    -- 2x2 tiles, same four numbers as the home dashboard, tiny
    -- one grid holds all six cells (4 stats + 2 actions): identical cell
    -- size, identical gutters, nothing hand-placed
    islandUi.Grid = mk("Frame", {
        Parent = islandUi.Details,
        Position = UDim2.new(0, 0, 0, 32),
        Size = UDim2.new(1, 0, 0, 62),
        BackgroundTransparency = 1,
    })
    mk("UIGridLayout", {
        Parent = islandUi.Grid,
        CellSize = UDim2.new(0.5, -3, 0, 28),
        CellPadding = UDim2.new(0, 6, 0, 6),
        SortOrder = Enum.SortOrder.LayoutOrder,
    })
    islandUi.Vals = {}
    local function islandTile(iconName, caption, order)
        local tile = mk("Frame", {
            Parent = islandUi.Grid,
            BackgroundColor3 = Theme.Themes.Default.Container,
            LayoutOrder = order
        })
        Theme:Register(tile, "BackgroundColor3", "Container")
        mk("UICorner", {Parent = tile, CornerRadius = UDim.new(0, 8)})
        mkIcon(iconName, tile, 11, "SubText", {
            AnchorPoint = Vector2.new(0, 0.5),
            Position = UDim2.new(0, 5, 0.5, 0),
            ImageTransparency = 0.1
        })
        Theme:Register(mk("TextLabel", {
            Parent = tile,
            Position = UDim2.new(0, 18, 0, 0),
            Size = UDim2.new(0.6, -18, 1, 0),
            BackgroundTransparency = 1,
            Text = caption,
            Font = Enum.Font.GothamMedium,
            TextSize = 9,
            TextXAlignment = Enum.TextXAlignment.Left,
        }), "TextColor3", "SubText")
        local val = mk("TextLabel", {
            Parent = tile,
            AnchorPoint = Vector2.new(1, 0.5),
            Position = UDim2.new(1, -5, 0.5, 0),
            Size = UDim2.new(0.4, -5, 1, 0),
            BackgroundTransparency = 1,
            Text = "--",
            Font = Enum.Font.GothamBold,
            TextSize = 10,
            TextXAlignment = Enum.TextXAlignment.Right,
        })
        Theme:Register(val, "TextColor3", "Text")
        islandUi.Vals[caption] = val
    end
    islandTile("zap", "FPS", 1)
    islandTile("clock", "Ping", 2)
    -- two actions as the grid's last row: bring the main window back,
    -- and show/hide the floating open button
    local function islandAction(text, order)
        -- two layers: the background container animates on press, the
        -- label above it never scales or moves
        local btn = mk("TextButton", {
            Parent = islandUi.Grid,
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Text = "",
            AutoButtonColor = false,
            LayoutOrder = order,
        })
        local bg = mk("Frame", {
            Parent = btn,
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundColor3 = Theme.Themes.Default.Container,
            BorderSizePixel = 0,
        })
        Theme:Register(bg, "BackgroundColor3", "Container")
        mk("UICorner", {Parent = bg, CornerRadius = UDim.new(0, 8)})
        local lbl = mk("TextLabel", {
            Parent = btn,
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundTransparency = 1,
            Text = text,
            Font = Enum.Font.GothamMedium,
            TextSize = 9,
            TextColor3 = Theme.Themes.Default.Text,
            ZIndex = 2,
        })
        Theme:Register(lbl, "TextColor3", "Text")
        btn.MouseEnter:Connect(function()
            tween(bg, {BackgroundColor3 = Theme.Themes.Default.Hover}, 0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
            tween(lbl, {TextColor3 = Theme.Themes.Default.Accent}, 0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        end)
        btn.MouseLeave:Connect(function()
            tween(bg, {BackgroundColor3 = Theme.Themes.Default.Container}, 0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
            tween(lbl, {TextColor3 = Theme.Themes.Default.Text}, 0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        end)
        return btn, lbl
    end
    local restoreBtn, restoreLbl = islandAction("Restore Window", 3)
    local fabBtn, fabBtnLbl = islandAction(windowObj.Fab and windowObj.Fab.Visible ~= false and "Hide FAB" or "Show FAB", 4)
    -- label tracks the real state, same pattern as Hide/Show FAB
    local function syncRestoreLabel()
        local gone = windowObj.Hidden or windowObj.Minimized
        restoreLbl.Text = gone and "Restore Window" or "Hide Window"
    end
    syncRestoreLabel()
    windowObj.SyncIslandLabels = function()
        syncRestoreLabel()
        if fabBtnLbl then
            fabBtnLbl.Text = windowObj.Fab and windowObj.Fab.Visible and "Hide FAB" or "Show FAB"
        end
    end
    restoreBtn.MouseButton1Click:Connect(function()
        if windowObj.Hidden then
            windowObj:Toggle()
            if windowObj.Minimize then windowObj.Minimize(false) end
        elseif windowObj.Minimized then
            if windowObj.Minimize then windowObj.Minimize(false) end
        else
            windowObj:Toggle()
        end
        task.delay(0.1, syncRestoreLabel)
    end)
    fabBtn.MouseButton1Click:Connect(function()
        local fabObj = windowObj.Fab
        if not fabObj then return end
        fabObj.Visible = not fabObj.Visible
        if fabBtnLbl then fabBtnLbl.Text = fabObj.Visible and "Hide FAB" or "Show FAB" end
        -- mirror into the Settings toggle (created later, so via windowObj)
        if windowObj.FabToggleHandle then
            windowObj.FabToggleHandle:Set(fabObj.Visible)
        end
    end)
    local function islandExpand(expand)
        if not islandUi.on then return end
        -- one ease-out curve for size and corners so the morph reads as
        -- a single motion; details fade in slightly after the frame moves
        tween(islandUi.Frame, {
            Size = expand and UDim2.new(0, 224, 0, 130) or UDim2.new(0, 150, 0, 26)
        }, 0.34, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
        -- expanded state glows: the outline leans accent while open,
        -- hover pushes it the rest of the way
        tween(islandStroke, {
            Color = expand and Theme.Themes.Default.Accent or Theme.Themes.Default.Border,
            Transparency = expand and 0.25 or 0.35
        }, 0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        -- corner snaps to the squircle almost immediately while the body
        -- keeps easing out: one direct expansion, no capsule in between
        tween(islandCorner, {
            CornerRadius = UDim.new(0, expand and 14 or 13)
        }, expand and 0.12 or 0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        tween(islandUi.Details, {
            GroupTransparency = expand and 0 or 1
        }, expand and 0.24 or 0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        -- the FPS tile carries the same number, so hide the pill's copy
        -- while expanded instead of showing it twice
        tween(islandUi.Fps, {
            TextTransparency = expand and 1 or 0
        }, 0.15, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        -- re-read window state each open so a keybind hide is reflected
        if expand and windowObj.SyncIslandLabels then windowObj.SyncIslandLabels() end
    end
    -- hover previews the expansion; click pins it open (and unpins).
    -- leaving collapses only when nothing is pinned. the press feedback
    -- is a stroke flash, not a scale dip: scaling the pill made the
    -- title look like it shrank and grew mid-transition
    track(islandUi.Frame.MouseEnter:Connect(function()
        islandUi.hover = true
        islandExpand(true)
        tween(islandStroke, {Transparency = 0.05}, 0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
    end))
    track(islandUi.Frame.MouseLeave:Connect(function()
        islandUi.hover = false
        if not islandUi.pinned then islandExpand(false) end
        -- pinned keeps the expanded glow, otherwise drop to rest
        tween(islandStroke, {Transparency = islandUi.pinned and 0.25 or 0.35}, 0.18, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
    end))
    track(islandUi.Frame.MouseButton1Click:Connect(function()
        islandUi.pinned = not islandUi.pinned
        islandExpand(islandUi.pinned or islandUi.hover)
        -- click feedback: quick accent flash on the outline only
        islandStroke.Color = Theme.Themes.Default.Accent
        islandStroke.Transparency = 0
        task.delay(0.09, function()
            if islandStroke.Parent then
                local open = islandUi.pinned or islandUi.hover
                tween(islandStroke, {
                    Color = open and Theme.Themes.Default.Accent or Theme.Themes.Default.Border,
                    Transparency = open and 0.25 or 0.35
                }, 0.22, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
            end
        end)
    end))
    track(RunService.RenderStepped:Connect(function(dt)
        islandUi.fpsFrames = islandUi.fpsFrames + 1
        islandUi.fpsAcc = islandUi.fpsAcc + dt
        if islandUi.fpsAcc >= 0.5 then
            islandUi.Fps.Text = tostring(math.floor(islandUi.fpsFrames / islandUi.fpsAcc + 0.5))
            if islandUi.Vals.FPS then islandUi.Vals.FPS.Text = tostring(math.floor(islandUi.fpsFrames / islandUi.fpsAcc + 0.5)) end
            islandUi.fpsFrames, islandUi.fpsAcc = 0, 0
        end
    end))
    task.spawn(function()
        while islandUi.Frame.Parent do
            local ping = 0
            pcall(function()
                ping = tonumber(game:GetService("Stats").Network.ServerStatsItem["Data Ping"]:GetValue()) or 0
            end)
            islandUi.Vals.Ping.Text = ping > 0 and string.format("%d", math.floor(ping + 0.5)) or "--"
            local up = math.floor(os.clock() - islandUi.start)
            islandUi.Up.Text = string.format("%d:%02d", math.floor(up / 60), up % 60)
            -- self-heal: a config-load callback can flip visibility behind
            -- our back, leaving the Settings toggle on while the island is
            -- hidden. the flag is the truth, so re-assert it every second
            if islandUi.Frame.Visible ~= islandUi.on or islandUi.Gui.Enabled ~= islandUi.on then
                islandUi.Gui.Enabled = islandUi.on
                islandUi.Frame.Visible = islandUi.on
            end
            task.wait(1)
        end
    end)
    windowObj.SetIsland = function(on)
        islandUi.on = on and true or false
        savedUi.Island = islandUi.on
        queueUiStateSave()
        islandUi.Gui.Enabled = islandUi.on
        islandUi.Frame.Visible = islandUi.on
        if islandUi.on then
            -- always comes back collapsed and clean
            islandUi.expanded = false
            islandUi.pinned = false
            islandUi.hover = false
            islandUi.Frame.Size = UDim2.new(0, 150, 0, 26)
            islandCorner.CornerRadius = UDim.new(0, 13)
            islandUi.Details.GroupTransparency = 1
        end
    end
    windowObj.GetIsland = function()
        return islandUi.on
    end

    -- settings tab
    local settingsTab = windowObj:CreateTab("Settings", 103, nil, "settings")
    -- assigned by the Window section below, read when Reset runs
    local toggleKeyHandle = nil

    local generalSec = settingsTab:CreateSection("General", "sliders")
    local antiAfkConn = nil
    -- one cleanup entry instead of one per toggle, otherwise cons grows every
    -- time the user flips Anti-AFK
    track(function()
        if antiAfkConn then
            pcall(function() antiAfkConn:Disconnect() end)
        end
    end)
    local function setAntiAfk(on)
        if antiAfkConn then
            antiAfkConn:Disconnect()
            antiAfkConn = nil
        end
        if on then
            antiAfkConn = Players.LocalPlayer.Idled:Connect(function()
                pcall(function()
                    VirtualUser:CaptureController()
                    VirtualUser:ClickButton1(Vector2.new(0, 0))
                end)
            end)
        end
    end
    setAntiAfk(true)

    generalSec:CreateToggle("Anti-AFK", true, function(val)
        setAntiAfk(val)
    end, "antiAfk", "shield-check")
    generalSec:CreateToggle("Enable Notifications", true, function(val)
        notifs.Enabled = val
    end, "enableNotifications", "bell")
    generalSec:CreateToggle("Queue on teleport", queueTpOn, function(v)
        queueTpOn = v and true or false
        writeQueuePref()
        if queueTpOn then
            local ok, why = armTeleportBoot("settings-toggle", nil, true)
            if not ok and why == "no-queue" then
                notifs:Notify("Queue on teleport", "This executor does not expose queue_on_teleport. Its AutoExec folder is the fallback.", 6, "warning")
            elseif not ok and why == "gate" then
                notifs:Notify("Queue on teleport", "Queue stays saved. It arms inside a FinWare loader session or a supported FinWare place.", 5, "info")
            end
        end
    end, "queueTeleport", "zap")
    -- named flag, excluded from config pack/unpack: a loaded config must
    -- never flip the island off behind the toggle's back. the pref lives
    -- only in RUI/ui.cfg via SetIsland
    generalSec:CreateToggle("Dynamic Island", windowObj.GetIsland and windowObj.GetIsland() or true, function(val)
        if windowObj.SetIsland then windowObj.SetIsland(val) end
    end, "dynamicIsland", "sparkles")
    -- mirrors the island's Show/Hide FAB button; default by platform
    windowObj.FabToggleHandle = generalSec:CreateToggle("Floating Button (FAB)", isMobile, function(val)
        if windowObj.Fab then windowObj.Fab.Visible = val end
        if windowObj.SyncIslandLabels then windowObj.SyncIslandLabels() end
    end, "showFab", "mouse-pointer-2")
    generalSec:CreateDivider()
    generalSec:CreateLabel("Session", "These only affect this execution.")
    generalSec:CreateButton("Destroy UI", function()
        Library:Confirm(
            "Destroy UI?",
            "Everything gets torn down. Re-execute the script to get it back.",
            function()
                Library:Unload()
            end,
            {Icon = "triangle-alert", Confirm = "Destroy", ConfirmIcon = "trash-2", Danger = true}
        )
    end, "Danger", "log-out")

    local keybindSec = settingsTab:CreateSection("Window", "keyboard")
    toggleKeyHandle = keybindSec:CreateKeybind("Toggle UI", windowObj.Keybind, function(keyCode)
        if not keyCode then return end
        windowObj:SetKeybind(keyCode)
        notifs:Notify("Keybind", "Now toggling with " .. keyCode.Name .. ".", 3)
    end, "toggleKeybind", "keyboard")
    keybindSec:CreateLabel("Locked", "Stops anyone closing or dragging the window", "info")
    keybindSec:CreateToggle("Lock Window", false, function(val)
        if val then
            windowObj:Lock()
        else
            windowObj:Unlock()
        end
    end, "lockWindow", "lock")

    -- customize moved into Settings as the bottom sections
    local displaySec = settingsTab:CreateSection("Display", "sliders")
    -- slider position comes back from the saved opacity, and every move writes
    -- it back through the debounce so a drag costs one file write
    local opacityStart = math.floor((1 - savedUi.Opacity) * 100 + 0.5)
    local opacityHandle = displaySec:CreateSlider("UI Opacity", 20, 100, opacityStart, function(val)
        windowObj.UserOpacity = 1 - (val / 100)
        savedUi.Opacity = windowObj.UserOpacity
        canvasGroup.GroupTransparency = windowObj.UserOpacity
        local shadow = shadowFrame:FindFirstChild("Shadow")
        if shadow then
            shadow.ImageTransparency = 1 - (0.6 * (val / 100))
        end
        queueUiStateSave()
    end, "uiOpacity", "sliders")
    displaySec:CreateButton("Reset to Default", function()
        -- back to the default theme
        Theme:SetTheme(DEFAULT_THEME)

        -- reset toggles/sliders
        Library:ResetAll()

        -- these two have no flag defaults of their own, put them back by hand
        if opacityHandle then
            opacityHandle:Set(98)
        else
            windowObj.UserOpacity = 0.02
            canvasGroup.GroupTransparency = windowObj.UserOpacity
        end
        if toggleKeyHandle then
            toggleKeyHandle:Set(Library.ToggleKeybind)
        else
            windowObj:SetKeybind(Library.ToggleKeybind)
        end

        -- the reset is itself a preference: store the defaults so the next
        -- execute comes up looking reset instead of bringing the old theme back
        savedUi.Opacity = 0.02
        saveUiState()

        -- put window back
        if windowObj.Maximized then
            windowObj.Maximized = false
            windowObj.PreMaxSize = nil
            windowObj.PreMaxPosition = nil
        end
        if windowObj.Minimized then
            windowObj.Minimized = false
            if not windowObj.Hidden then
                dragBar.Visible = true
            end
            syncMinimizedUi()
        end
        tween(canvasGroup, {Size = windowObj.DefaultSize, Position = windowObj.DefaultPosition}, 0.4, Enum.EasingStyle.Quint)
        if shadowFrame and shadowFrame.Parent then
            tween(shadowFrame, {Size = windowObj.DefaultSize, Position = windowObj.DefaultPosition}, 0.4, Enum.EasingStyle.Quint)
        end

        -- go home
        if windowObj.Tabs and windowObj.Tabs[1] and windowObj.Tabs[1].Select then
            windowObj.Tabs[1].Select()
        end

        -- fab back to the left, and that becomes the new saved spot
        if fab then
            local defaultPos = UDim2.new(0, 0, 0.5, 0)
            fabStoredPos = defaultPos
            fabTargetPos = defaultPos
            fabCurrentPos = defaultPos
            fab.Position = defaultPos
            saveFabPos(defaultPos)
        end

        -- unhide if hidden
        if windowObj.Hidden then
            windowObj.Hidden = false
            canvasGroup.GroupTransparency = windowObj.UserOpacity
            canvasGroup.Visible = true
            shadowFrame.Visible = true
            if dragBar then dragBar.Visible = true end
        end

        notifs:Notify("Reset", "UI reset to default.", 3)
    end, "Default", "rotate-cw")
    local themeSec = settingsTab:CreateSection("Theme Presets", "palette")
    local presetIcons = {
        FinWare = "moon",
        Dark = "moon",
        Light = "sun",
        Forest = "wind",
        Ruby = "heart",
        Ocean = "droplet",
        Ember = "flame",
        Vaporwave = "brush",
        Mint = "snowflake",
        Cyber = "zap",
        Sakura = "wand-sparkles",
        Slate = "layout-grid"
    }
    -- fixed colours so switching themes never repaints a preset's own icon
    local presetColors = {
        FinWare = Color3.fromRGB(79, 195, 255),
        Dark = Color3.fromRGB(220, 220, 230),
        Light = Color3.fromRGB(40, 60, 100),
        Forest = Color3.fromRGB(90, 215, 110),
        Ruby = Color3.fromRGB(255, 85, 85),
        Ocean = Color3.fromRGB(90, 215, 235),
        Ember = Color3.fromRGB(255, 138, 60),
        Vaporwave = Color3.fromRGB(255, 110, 220),
        Mint = Color3.fromRGB(26, 140, 110),
        Cyber = Color3.fromRGB(170, 255, 80),
        Sakura = Color3.fromRGB(240, 120, 165),
        Slate = Color3.fromRGB(240, 180, 90)
    }
    for _, name in ipairs({"FinWare", "Dark", "Light", "Forest", "Ruby", "Ocean", "Ember", "Vaporwave", "Mint", "Cyber", "Sakura", "Slate"}) do
        themeSec:CreateButton(name, function()
            Theme:SetTheme(name)
            queueUiStateSave()
            notifs:Notify("Theme", "Switched to " .. name .. " theme.", 2)
        end, "Default", presetIcons[name], presetColors[name])
    end

    -- config tab, own home between Servers and Settings. hand built so the list
    -- scrolls and the row buttons sit side by side
    windowObj:CreateTab("Config", 102, BuildConfigTab, "folder")

    -- about tab, last in the sidebar
    windowObj:CreateTab("About", 104, BuildAboutTab, "book")

    -- for SetScriptInfo
    function windowObj:SetScriptInfo(text)
        if windowObj.infoBox then
            windowObj.infoBox.Text = text
            local home = windowObj.Tabs and windowObj.Tabs[1]
            if home and home.RefreshLayout then
                task.defer(home.RefreshLayout)
            end
        end
    end

    function windowObj:SetTitle(newTitle)
        if titleLbl then
            titleLbl.Text = newTitle
        end
    end

    function windowObj:Toggle()
        if windowObj.Locked and not windowObj.Hidden then return end
        setHidden(not windowObj.Hidden)
    end

    function windowObj:SelectTab(name)
        for _, t in ipairs(self.Tabs) do
            if t.Name == name and t.Select then
                t.Select()
                return true
            end
        end
        return false
    end

    -- configs grab the bits that arent flags. position is saved in pixels then
    -- turned back into an offset because the canvas is center anchored
    local function viewport()
        return (Workspace.CurrentCamera and Workspace.CurrentCamera.ViewportSize) or Vector2.new(1920, 1080)
    end

    function windowObj:CollectConfig()
        return {
            Tab = windowObj.CurrentTab and windowObj.CurrentTab.Name or nil,
            Size = {math.floor(canvasGroup.Size.X.Offset), math.floor(canvasGroup.Size.Y.Offset)},
            Pos = {math.floor(canvasGroup.AbsolutePosition.X), math.floor(canvasGroup.AbsolutePosition.Y)}
        }
    end

    function windowObj:ApplyConfig(data)
        local vp = viewport()
        -- use the target size for position math, the tween has not committed
        -- the new Size when this function runs
        local targetW = canvasGroup.Size.X.Offset
        local targetH = canvasGroup.Size.Y.Offset

        if data.Size and type(data.Size) == "table" then
            local w = tonumber(data.Size[1]) or size.X.Offset
            local h = tonumber(data.Size[2]) or size.Y.Offset
            w = math.clamp(w, 400, math.max(400, vp.X - 20))
            h = math.clamp(h, 260, math.max(260, vp.Y - TOPBAR - 20))
            targetW, targetH = w, h
            windowObj.Maximized = false
            windowObj.Minimized = false
            if introDone then
                tween(canvasGroup, {Size = UDim2.new(0, w, 0, h)}, 0.3)
                if shadowFrame and shadowFrame.Parent then
                    shadowFrame.Size = UDim2.new(0, w, 0, h)
                end
            else
                -- still loading: finishLoading expands to this instead
                introTargetSize = UDim2.new(0, w, 0, h)
            end
        end

        if data.Pos and type(data.Pos) == "table" then
            local w, h = targetW, targetH
            local ax = tonumber(data.Pos[1]) or (vp.X - w) / 2
            local ay = tonumber(data.Pos[2]) or (vp.Y - h) / 2
            ax = math.clamp(ax, 0, math.max(0, vp.X - w))
            ay = math.clamp(ay, TOPBAR, math.max(TOPBAR, vp.Y - h))
            local ox = ax - vp.X * canvasGroup.Position.X.Scale + w / 2
            local oy = ay - vp.Y * canvasGroup.Position.Y.Scale + h / 2
            canvasGroup.Position = UDim2.new(canvasGroup.Position.X.Scale, math.floor(ox), canvasGroup.Position.Y.Scale, math.floor(oy))
        end

        if data.Tab then
            task.defer(function()
                windowObj:SelectTab(data.Tab)
            end)
        end

        -- a loaded size can un-collapse the bar; put the hint back with it
        syncMinimizedUi()
    end

    -- open home first
    homeTab.Select()

    table.insert(self.Windows, windowObj)

    if options.Config then
        -- give the tabs a beat to build first so flags land on real elements
        task.spawn(function()
            task.wait(0.6)
            if not self.Unloaded then
                self:LoadConfig(options.Config, windowObj.ConfigFolder, windowObj)
            end
        end)
    else
        -- the Auto config of this folder, applied by itself. explicit
        -- options.Config wins over it, and a folder with no star stays put
        task.spawn(function()
            task.wait(0.6)
            if not self.Unloaded then
                self:ApplyAutoConfig(windowObj.ConfigFolder, windowObj)
            end
        end)
    end

    -- gate goes up last so it covers everything, stays til the key checks out
    if options.KeySystem then
        if self.Gate then
            -- someone else already owns the gate, wait on em then pop ours
            task.spawn(function()
                while not self.Gate() do task.wait(0.1) end
                if not self.Unloaded then
                    buildKeyGate(options.KeySystem)
                end
            end)
        else
            buildKeyGate(options.KeySystem)
        end
    end

    -- ---- search palette ----
    -- titlebar button opens a small overlay that matches tab, section and
    -- element names; a result jumps to its tab and scrolls the section in.
    -- state hangs off one table to stay under the local-variable ceiling
    local searchUi = { open = false, gen = 0 }
    searchUi.btn = mk("TextButton", {
        Parent = topbar,
        AnchorPoint = Vector2.new(1, 0.5),
        Position = UDim2.new(1, -(HEADER_PAD + HEADER_DISCORD_W + 8 + KEY_CLOCK_W + 8), 0.5, 0),
        Size = UDim2.new(0, 24, 0, 24),
        BackgroundColor3 = Theme.Themes.Default.Section,
        BorderSizePixel = 0,
        Text = "",
        AutoButtonColor = false
    })
    Theme:Register(searchUi.btn, "BackgroundColor3", "Section")
    mk("UICorner", { Parent = searchUi.btn, CornerRadius = UDim.new(0, 7) })
    mkIcon("search", searchUi.btn, 12, "Text", {
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.new(0.5, 0, 0.5, 0),
        ImageTransparency = 0.15
    })
    track(searchUi.btn.MouseEnter:Connect(function()
        tween(searchUi.btn, {BackgroundColor3 = Theme.Themes.Default.Hover}, 0.2)
    end))
    track(searchUi.btn.MouseLeave:Connect(function()
        tween(searchUi.btn, {BackgroundColor3 = Theme.Themes.Default.Section}, 0.2)
    end))

    searchUi.overlay = mk("Frame", {
        Parent = canvasGroup,
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundColor3 = Color3.new(0, 0, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Visible = false,
        Active = true,
        ZIndex = 300
    })
    searchUi.panel = mk("CanvasGroup", {
        Parent = searchUi.overlay,
        AnchorPoint = Vector2.new(0.5, 0),
        Position = UDim2.new(0.5, 0, 0, 44),
        Size = UDim2.new(0, 340, 0, 44),
        BackgroundColor3 = Theme.Themes.Default.Section,
        BorderSizePixel = 0,
        GroupTransparency = 0,
        ZIndex = 301
    })
    Theme:Register(searchUi.panel, "BackgroundColor3", "Section")
    mk("UICorner", { Parent = searchUi.panel, CornerRadius = UDim.new(0, 12) })
    -- kept: a UIStroke on the group itself is not multiplied by
    -- GroupTransparency, so it has to fade on its own
    local searchStroke = mk("UIStroke", { Parent = searchUi.panel, Thickness = 1, Color = Theme.Themes.Default.Border, Transparency = 0.3 })
    Theme:Register(searchStroke, "Color", "Border")
    mkIcon("search", searchUi.panel, 12, "SubText", {
        AnchorPoint = Vector2.new(0, 0.5),
        Position = UDim2.new(0, 14, 0, 20),
        ImageTransparency = 0.2,
        ZIndex = 302
    })
    searchUi.input = mk("TextBox", {
        Parent = searchUi.panel,
        Position = UDim2.new(0, 34, 0, 0),
        Size = UDim2.new(1, -76, 0, 40),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Text = "",
        PlaceholderText = "search tabs, sections, elements...",
        PlaceholderColor3 = Theme.Themes.Default.SubText,
        Font = Enum.Font.Code,
        TextSize = 12,
        TextColor3 = Theme.Themes.Default.Text,
        TextXAlignment = Enum.TextXAlignment.Left,
        ClearTextOnFocus = false,
        ZIndex = 302
    })
    local searchClose = mk("TextButton", {
        Parent = searchUi.panel,
        AnchorPoint = Vector2.new(1, 0),
        Position = UDim2.new(1, -12, 0, 11),
        Size = UDim2.new(0, 18, 0, 18),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Text = "X",
        Font = Enum.Font.GothamBold,
        TextSize = 11,
        TextColor3 = Theme.Themes.Default.SubText,
        AutoButtonColor = false,
        ZIndex = 302
    })
    searchUi.results = mk("ScrollingFrame", {
        Parent = searchUi.panel,
        Position = UDim2.new(0, 6, 0, 44),
        Size = UDim2.new(1, -12, 0, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ScrollBarThickness = 0,
        CanvasSize = UDim2.new(0, 0, 0, 0),
        ZIndex = 301,
        ClipsDescendants = true
    })
    mk("UIListLayout", {
        Parent = searchUi.results,
        SortOrder = Enum.SortOrder.LayoutOrder,
        Padding = UDim.new(0, 2)
    })
    mk("UIPadding", { Parent = searchUi.results, PaddingTop = UDim.new(0, 2), PaddingBottom = UDim.new(0, 4) })

    local function searchEscape(text)
        return (text:gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"))
    end
    local function searchHighlight(name, query)
        local lower = string.lower(name)
        local at = string.find(lower, query, 1, true)
        if not at then return searchEscape(name) end
        local before = searchEscape(string.sub(name, 1, at - 1))
        local match = searchEscape(string.sub(name, at, at + #query - 1))
        local after = searchEscape(string.sub(name, at + #query))
        return before .. '<font color="#4FC3FF"><b>' .. match .. "</b></font>" .. after
    end
    local function setSearchInteractivity(open)
        windowObj.SearchOpen = open
        -- tabs stop taking clicks while the palette is up; the overlay
        -- also blocks, this makes it explicit and restores cleanly
        for _, tab in ipairs(windowObj.Tabs) do
            if tab.Button then tab.Button.Active = not open end
        end
    end
    local function closeSearch(instant)
        searchUi.open = false
        setSearchInteractivity(false)
        pcall(function() searchUi.input:ReleaseFocus(false) end)
        if instant then
            searchUi.overlay.Visible = false
            searchUi.overlay.BackgroundTransparency = 1
            searchUi.panel.GroupTransparency = 0
            searchUi.panel.Size = UDim2.new(0, 340, 0, 44)
            searchUi.results.Size = UDim2.new(1, -12, 0, 0)
            return
        end
        -- fade out only, short and even
        tween(searchUi.overlay, {BackgroundTransparency = 1}, 0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
        tween(searchUi.panel, {GroupTransparency = 1}, 0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
        tween(searchStroke, {Transparency = 1}, 0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
        task.delay(0.16, function()
            if not searchUi.open then searchUi.overlay.Visible = false end
        end)
    end
    local function openSearch()
        searchUi.open = true
        setSearchInteractivity(true)
        searchUi.overlay.Visible = true
        searchUi.overlay.BackgroundTransparency = 1
        searchUi.panel.GroupTransparency = 1
        -- fade in only
        tween(searchUi.overlay, {BackgroundTransparency = 0.4}, 0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        tween(searchUi.panel, {GroupTransparency = 0}, 0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        tween(searchStroke, {Transparency = 0.3}, 0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
        searchUi.input.Text = ""
        task.defer(function() pcall(function() searchUi.input:CaptureFocus() end) end)
    end
    local function scrollToSection(tab, sectionName)
        if not (sectionName and tab.SectionDefs and tab.ContentScroll) then return end
        local idx = nil
        for i, d in ipairs(tab.SectionDefs) do
            if d.Name == sectionName then idx = i break end
        end
        local ref = idx and tab.SectionRefs and tab.SectionRefs[idx]
        local sc = tab.ContentScroll
        if not (ref and ref.Frame and ref.Frame.Parent and sc) then return end
        local target = ref.Frame.AbsolutePosition.Y - sc.AbsolutePosition.Y + sc.CanvasPosition.Y - 12
        TweenService:Create(sc, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
            CanvasPosition = Vector2.new(sc.CanvasPosition.X, math.max(0, target))
        }):Play()
    end
    local function jumpTo(entry)
        closeSearch(true)
        -- belt and braces: the guard in SelectTab must be clear by now
        windowObj.SearchOpen = false
        if entry.Tab then
            local switched = false
            pcall(function()
                switched = windowObj:SelectTab(entry.Tab.Name)
            end)
            if not switched then
                -- either already on the tab (fine) or a stuck switch lock:
                -- clear it and retry once so a dead click can't persist
                windowObj.switching = false
                pcall(function()
                    switched = windowObj:SelectTab(entry.Tab.Name)
                end)
            end
        end
        -- content builds lazily on first open, so the scroll target can be
        -- missing right after the switch: retry briefly instead of giving up
        task.spawn(function()
            for attempt = 1, 6 do
                if entry.Section and entry.Tab and entry.Tab.SectionRefs then
                    local idx = nil
                    for i, d in ipairs(entry.Tab.SectionDefs or {}) do
                        if d.Name == entry.Section then idx = i break end
                    end
                    local ref = idx and entry.Tab.SectionRefs[idx]
                    if ref and ref.Frame and ref.Frame.Parent then
                        scrollToSection(entry.Tab, entry.Section)
                        return
                    end
                end
                task.wait(0.1)
            end
        end)
    end
    local function renderResults()
        searchUi.gen = searchUi.gen + 1
        local gen = searchUi.gen
        for _, child in ipairs(searchUi.results:GetChildren()) do
            if child:IsA("TextButton") or child:IsA("TextLabel") then child:Destroy() end
        end
        local query = string.lower(searchUi.input.Text:gsub("^%s+", ""):gsub("%s+$", ""))
        local shown = 0
        local function addRow(kind, iconName, name, tabName, section)
            if shown >= 40 then return end
            if not string.find(string.lower(name), query, 1, true) then return end
            shown = shown + 1
            local rowIndex = shown
            local row = mk("TextButton", {
                Parent = searchUi.results,
                Size = UDim2.new(1, -4, 0, 32),
                BackgroundColor3 = Theme.Themes.Default.Container,
                BackgroundTransparency = 1,
                BorderSizePixel = 0,
                Text = "",
                AutoButtonColor = false,
                LayoutOrder = rowIndex
            })
            mk("UICorner", { Parent = row, CornerRadius = UDim.new(0, 8) })
            mkIcon(iconName, row, 12, "SubText", {
                AnchorPoint = Vector2.new(0, 0.5),
                Position = UDim2.new(0, 10, 0.5, 0),
                ImageTransparency = 0.15
            })
            local nameLbl = mk("TextLabel", {
                Parent = row,
                Position = UDim2.new(0, 30, 0, 0),
                Size = UDim2.new(1, -120, 1, 0),
                BackgroundTransparency = 1,
                RichText = true,
                Text = searchHighlight(name, query),
                Font = Enum.Font.GothamMedium,
                TextSize = 12,
                TextColor3 = Theme.Themes.Default.Text,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextTruncate = Enum.TextTruncate.AtEnd
            })
            local where = tabName
            if kind ~= "TAB" and section then where = tabName .. " / " .. section end
            mk("TextLabel", {
                Parent = row,
                AnchorPoint = Vector2.new(1, 0),
                Position = UDim2.new(1, -10, 0, 0),
                Size = UDim2.new(0, 120, 1, 0),
                BackgroundTransparency = 1,
                Text = where,
                Font = Enum.Font.Code,
                TextSize = 9,
                TextColor3 = Theme.Themes.Default.SubText,
                TextXAlignment = Enum.TextXAlignment.Right,
                TextTruncate = Enum.TextTruncate.AtEnd
            })
            row.MouseEnter:Connect(function()
                tween(row, {BackgroundTransparency = 0.55}, 0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
            end)
            row.MouseLeave:Connect(function()
                tween(row, {BackgroundTransparency = 1}, 0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
            end)
            -- activate on click and on a clean tap: inside a scrolling
            -- list some clients hold MouseButton1Click back, a tap that
            -- never travels is unambiguous
            local pressAt = nil
            local function activate()
                -- surface failures instead of dying silently: a blocked
                -- switch is otherwise indistinguishable from a dead click
                local ok, err = pcall(jumpTo, {Tab = t, Section = section})
                if not ok then
                    pcall(function() Library:Notify("Search error", tostring(err), 6, "error") end)
                end
            end
            row.MouseButton1Click:Connect(activate)
            row.InputBegan:Connect(function(input)
                if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
                    pressAt = input.Position
                end
            end)
            row.InputEnded:Connect(function(input)
                if not pressAt then return end
                local dx = input.Position.X - pressAt.X
                local dy = input.Position.Y - pressAt.Y
                pressAt = nil
                if dx * dx + dy * dy <= 100 then activate() end
            end)
            -- staggered fade-slide in, invalidated by the next search
            row.BackgroundTransparency = 1
            nameLbl.TextTransparency = 1
            task.delay(0.012 * rowIndex, function()
                if gen ~= searchUi.gen or not row.Parent then return end
                tween(nameLbl, {TextTransparency = 0}, 0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
            end)
        end
        if query ~= "" then
            for _, t in ipairs(windowObj.Tabs) do
                addRow("TAB", "layout-grid", t.Name, t.Name, nil)
                for _, sec in ipairs(t.SectionDefs or {}) do
                    addRow("SECTION", "folder", sec.Name, t.Name, sec.Name)
                    for _, comp in ipairs(sec.Components or {}) do
                        addRow("ELEMENT", "list", comp.Name or "?", t.Name, sec.Name)
                    end
                end
            end
        end
        if query ~= "" and shown == 0 then
            local empty = mk("TextLabel", {
                Parent = searchUi.results,
                Size = UDim2.new(1, -4, 0, 32),
                BackgroundTransparency = 1,
                Text = "no matches for \"" .. searchUi.input.Text .. "\"",
                Font = Enum.Font.Code,
                TextSize = 11,
                TextColor3 = Theme.Themes.Default.SubText,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextTransparency = 1,
                LayoutOrder = 1
            })
            task.delay(0.03, function()
                if gen == searchUi.gen and empty.Parent then
                    tween(empty, {TextTransparency = 0}, 0.15)
                end
            end)
        end
        searchUi.results.CanvasSize = UDim2.new(0, 0, 0, shown * 34 + 8)
        local visibleRows = math.min(shown, 8)
        tween(searchUi.panel, {Size = UDim2.new(0, 340, 0, 44 + visibleRows * 34 + (shown > 0 and 6 or 0))}, 0.18, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
        tween(searchUi.results, {Size = UDim2.new(1, -12, 0, visibleRows * 34 + 4)}, 0.18, Enum.EasingStyle.Quint, Enum.EasingDirection.Out)
    end
    searchUi.input:GetPropertyChangedSignal("Text"):Connect(renderResults)
    searchClose.MouseButton1Click:Connect(function() closeSearch() end)
    searchUi.overlay.InputBegan:Connect(function(input)
        if input.UserInputType == Enum.UserInputType.MouseButton1 or input.UserInputType == Enum.UserInputType.Touch then
            local p = input.Position
            local pp, ps = searchUi.panel.AbsolutePosition, searchUi.panel.AbsoluteSize
            if p.X < pp.X or p.X > pp.X + ps.X or p.Y < pp.Y or p.Y > pp.Y + ps.Y then
                closeSearch()
            end
        end
    end)
    searchUi.btn.MouseButton1Click:Connect(function()
        if searchUi.open then closeSearch() else openSearch() end
    end)

    return windowObj
end

-- small public animations other scripts can reuse. no gate logic lives here,
-- just effects against a GuiObject the caller already has.
function Library:Burst(parent, count, pulse)
    if not parent or not parent.Parent then return end
    count = count or 20
    local colors = {
        Theme.Themes.Default.Accent,
        Color3.fromRGB(190, 125, 255),
        Color3.fromRGB(80, 215, 130),
        Color3.fromRGB(255, 185, 65),
        Color3.fromRGB(90, 180, 255)
    }
    local layer = mk("Frame", {
        Parent = parent,
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1,
        ZIndex = 8
    })
    for i = 1, count do
        local angle = (i / count) * math.pi * 2 + math.random() * 0.3
        local dist = 70 + math.random() * 45
        local piece = mk("Frame", {
            Parent = layer,
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.new(0.5, 0, 0.5, 0),
            Size = UDim2.new(0, math.random(4, 7), 0, math.random(3, 5)),
            BackgroundColor3 = colors[math.random(#colors)],
            BorderSizePixel = 0,
            Rotation = math.random(0, 360),
            ZIndex = 10
        })
        mk("UICorner", {Parent = piece, CornerRadius = UDim.new(0, 2)})
        local t = 0.55 + math.random() * 0.3
        tween(piece, {
            Position = UDim2.new(0.5, math.cos(angle) * dist, 0.5, math.sin(angle) * dist * 0.85 + 14),
            Rotation = piece.Rotation + math.random(-260, 260)
        }, t, Enum.EasingStyle.Quint)
        task.delay(t * 0.6, function()
            tween(piece, {BackgroundTransparency = 1}, t * 0.8)
        end)
        task.delay(t * 1.5 + 0.2, function()
            piece:Destroy()
        end)
    end
    if pulse then
        local ring = mk("Frame", {
            Parent = layer,
            AnchorPoint = Vector2.new(0.5, 0.5),
            Position = UDim2.new(0.5, 0, 0.5, 0),
            Size = UDim2.new(0, 40, 0, 40),
            BackgroundTransparency = 1,
            ZIndex = 9
        })
        mk("UICorner", {Parent = ring, CornerRadius = UDim.new(1, 0)})
        local stroke = mk("UIStroke", {
            Parent = ring, Thickness = 2,
            Color = Theme.Themes.Default.Accent, Transparency = 0.2
        })
        tween(ring, {Size = UDim2.new(0, 160, 0, 160)}, 0.7, Enum.EasingStyle.Quint)
        tween(stroke, {Transparency = 1}, 0.7)
        task.delay(0.85, function() ring:Destroy() end)
    end
    task.delay(1.4, function()
        if layer.Parent then layer:Destroy() end
    end)
end

function Library:Shake(parent, amount)
    if not parent or not parent.Parent then return end
    amount = amount or 6
    local start = parent.Position
    for i = 1, 5 do
        local shift = (i % 2 == 0) and amount or -amount
        tween(parent, {
            Position = UDim2.new(start.X.Scale, start.X.Offset + shift,
                                 start.Y.Scale, start.Y.Offset)
        }, 0.05, Enum.EasingStyle.Sine)
        task.wait(0.05)
    end
    tween(parent, {Position = start}, 0.1, Enum.EasingStyle.Sine)
end

-- globals so u can just do RUI:CreateWindow after loading it, and so
-- keysystem.lua has somewhere to register its service
-- NOTE: has to sit BEFORE the return, a return has to be the last line of a
-- block or the whole file is a syntax error
_G.RUI = Library
local genv = getgenv and getgenv() or nil
if genv then
    genv.RUI = Library
end

return Library
