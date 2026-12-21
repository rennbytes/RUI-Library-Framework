--[==[
===============================================================================
 RUI - LIBRARY GUIDE (read this first, human or agent)
===============================================================================

 RUI is a single-file Roblox UI library. No dependencies, everything is built
 with Instance.new. Load it from a local file, then talk to it through the
 tables it hands back.

 1) LOAD
 --------------------------------------------------------------------------
 local RUI = loadstring(readfile("rui.lua"))()
 -- the lib also sets _G.RUI and getgenv().RUI, so a second script can reuse it
 local RUI = _G.RUI or loadstring(readfile("rui.lua"))()

 2) CREATE A WINDOW
 --------------------------------------------------------------------------
 local Win = RUI:CreateWindow({
     Title = "My Script",                -- top bar text, default "RUI"
     Size = UDim2.new(0, 600, 0, 400),   -- optional, phones get smaller defaults
     Resizable = true,                   -- default true, bottom-right grip
     Config = "MySetup",                 -- optional config to auto-load on start
     ConfigScope = "MyScript",           -- optional config folder name, see 5
     KeySystem = { ... },                -- optional key gate, see section 10
 })

 Six tabs always exist and are pinned by layout order:
     Home (1) | Servers (100) | Customize (101) | Config (102)
     Settings (103) | About (104)
 Your own tabs fill the gap between Home and Servers (orders start at 10)
 unless you pass an explicit layoutOrder to CreateTab.

 3) TABS
 --------------------------------------------------------------------------
 local Tab = Win:CreateTab("Aimbot")            -- order 10, 11, 12...
 local Tab = Win:CreateTab("Aimbot", 5)         -- explicit order
 local Tab = Win:CreateTab("Raw", nil, function(tabObj, container) ... end)

 Tabs are LAZY. CreateSection only records definitions; the real Instances
 appear the first time that tab is opened. So never try to grab instances
 right after creating a tab, and don't expect callbacks to fire before then.

 4) SECTIONS AND ELEMENTS
 --------------------------------------------------------------------------
 local Sec = Tab:CreateSection("Main")          -- optional 2nd arg: icon name

 Sec:CreateButton(name, callback[, variant][, icon])   -- nil/"Default", "Accent", "Danger"
 Sec:CreateLabel(title[, description][, icon])
 Sec:CreateDivider()
 Sec:CreateToggle(name, default, callback[, flagName][, icon])
 Sec:CreateSlider(name, min, max, default, callback[, flagName][, icon])
 Sec:CreateDropdown(name, itemsTable, default, callback[, flagName][, icon])
 Sec:CreateInput(name, default, placeholder, callback[, flagName][, icon])
 Sec:CreateKeybind(name, Enum.KeyCode.X, callback[, flagName][, icon])

 Every Create* also takes a table:
     Sec:CreateToggle{ Name = "ESP", Default = false, Flag = "esp.enabled",
                       Icon = "eye", Callback = function(v) end }

 Callbacks receive the new value:
     toggle -> boolean   slider -> number   dropdown -> string
     input  -> string    keybind -> Enum.KeyCode
 They are wrapped in pcall/spawn, so an error in one won't kill the UI.
 Set RUI.Debug = true to see those errors as notifications.

 Create* returns a handle for stateful elements: handle:Get() / handle:Set(value).
 Dropdowns also have handle:SetItems(items[, keepValue]).

 5) FLAGS AND CONFIGS
 --------------------------------------------------------------------------
 Every stateful element gets a flag automatically; that is what configs save.
 Auto names are positional, so pass your own flag to keep a config stable
 when you reorder things:
     Sec:CreateToggle("ESP", false, cb, "esp.enabled")

     RUI:SaveConfig("main")
     RUI:LoadConfig("main")
     RUI:DeleteConfig("main")
     RUI:RenameConfig("main", "better")
     RUI:GetConfigs()      -- array of names
     RUI:ResetAll()        -- every flag back to its default

 Configs are PER SCRIPT, not global. The folder is:
     RUI/<scope>/Configs/<name>.cfg
 and <scope> is resolved once, in this order:
     1. CreateWindow{ ConfigScope = "Name" }
     2. getgenv().RUI_CONFIG_SCOPE = "Name"
     3. the name of the script that loaded the lib
     4. the chunk that script was compiled from, =name.lua or @path
     5. nothing detectable -> the shared RUI/Configs, one line in the console

The window Title is NOT part of that. It is display text and four tools can
all be titled "FinWare". Same-named scripts are kept apart by claiming the
name: the first one into the folder writes <folder>/owner.json with its
script id, a different id takes FinWare-2, then -3 and so on up to -12.
Delete owner.json to hand the folder back to whoever claims it next.

Star a config in the Config tab and its folder applies it by itself the next
time that window is made. The star is <folder>/auto.json, one per folder, so
it never crosses into another script's saves. options.Config beats the star.

     RUI:GetConfigFolder()        -> "RUI/MyScript/Configs"
     RUI:GetConfigScope()         -> "MyScript", or nil on the shared folder
     RUI:SetConfigScope("Other")  -> switch folder, returns the new path
     RUI:SetConfigScope(nil)      -> back to the shared RUI/Configs
     RUI:SetAutoConfig("Main")    -> star Main for this folder
     RUI:SetAutoConfig(nil)       -> clear the star
     RUI:GetAutoConfig()          -> "Main", or nil

 Contents are JSON and the names are mirrored into <folder>/index.json so
 GetConfigs still works on an executor with no listfolder. The built-in
 Config tab (order 102) is the same thing with a face: save card on top,
 saved configs listed under it, and the buttons that act on the picked name.

 6) THEMES
 --------------------------------------------------------------------------
     RUI:GetThemes()       -> {"Dark","Light","FinWare","Forest","Ruby","Ocean"}
     RUI:GetCurrentTheme() -> name string (default "FinWare")
     RUI:SetTheme("Ruby")  -> name on success, false if unknown
     RUI:AddTheme("Mine", { Accent = Color3.fromRGB(0,255,170) })

 AddTheme merges over the current theme, so a partial table is fine. It only
 accepts Color3 values and rejects the name "Default".
 Keys: Background, Container, Section, Border, Accent, Text, SubText, Hover,
       Click, Notification, Shadow.

 7) NOTIFICATIONS
 --------------------------------------------------------------------------
 RUI:Notify(title, description[, seconds[, kind[, long[, icon]]]])
 RUI:Notify{ Title =, Content =, Duration =, Type = "warning", Long = true,
             Icon = "star" }
 Up to 3 on screen, the rest queue automatically. Kinds: nil/"normal",
 "info", "success", "warning", "error". Shorthands: NotifyInfo, NotifySuccess,
 NotifyWarning, NotifyError, NotifyEvent, NotifyLong.

 8) DIALOGS - usable from any script that loads RUI
 --------------------------------------------------------------------------
 RUI:Alert(title, content[, { Icon, Confirm, ConfirmIcon, Width }])
 RUI:Confirm(title, content, onConfirm[, { Icon, Confirm, ConfirmIcon,
             Cancel, CancelIcon, Danger, Width }])
 RUI:Prompt{ Title, Content, Icon, Text, Placeholder, FieldIcon, FieldMax,
             Confirm, ConfirmIcon, Cancel, CancelIcon, Danger, Width,
             OnConfirm = function(value) end }
 RUI:Modal{
     Title, Content, Icon, Width,
     Field = { Text, Placeholder, Icon, MaxLength },  -- one text box
     Confirm = "Yes", ConfirmIcon = "check",
     Cancel = "No", CancelIcon = "x",               -- Cancel = false hides it
     Danger = true,                                  -- red confirm glyph
     CloseOnClickOutside = false,
     Pages = { {...}, {...} },                       -- wizard mode
     OnConfirm = function(value) end
 }
 RUI:Onboarding(title, pages, onFinish)
 RUI:GameModal{ Title, Desc, Info, Icon, Image, Creator, PlaceId, Url, ... }

 Dialog icons take ANY of these, same resolver as every element:
     "pencil"                        -- a name from RUI:GetIcons()
     "MyIcon"                        -- a name added with RUI:AddIcons{ MyIcon = id }
     "rbxassetid://123456"           -- a raw asset id
     "https://.../icon.png"          -- a direct image url
     { Image = id, Offset = Vector2.new(x, y), Size = Vector2.new(w, h) }  -- sheet
 An unknown name hides the icon instead of erroring, so a typo is quiet.

 9) WINDOW METHODS AND FIELDS
 --------------------------------------------------------------------------
     Win:SetTitle("New")        Win:Toggle()          -- show/hide
     Win:Lock()                 Win:Unlock()          -- freeze close/drag/min/max/escape
     Win:SelectTab("Name")      -- returns true/false
     Win:SetKeybind(Enum.KeyCode.RightShift)
     Win:SetScriptInfo(text)    -- body text shown on the Home tab
     Win:CollectConfig()        -- {Tab, Size={w,h}, Pos={x,y}}
     Win:ApplyConfig(data)      -- apply a CollectConfig snapshot

 Fields you can read/write:
     Win.Tabs, Win.CurrentTab, Win.Hidden, Win.Minimized, Win.Maximized,
     Win.Locked, Win.Keybind, Win.UserOpacity  (0 = opaque, 1 = invisible)

     RUI:GetWindow()   -- first window
     RUI.Windows       -- every window ever made
     RUI:Unload()      -- destroy all GUIs and connections

 10) KEY SYSTEM (optional)
 --------------------------------------------------------------------------
 Register a service BEFORE CreateWindow:

     RUI.Services.demo = {                   -- or RUI:RegisterService("demo", def)
         Name = "Demo",
         New = function()
             return {
                 Verify = function(key)
                     if key == "letmein" then
                         getgenv().SCRIPT_KEY = key    -- your script waits on this
                         return true, "Key valid"      -- passed, message
                     end
                     return false, "Wrong key"         -- failed, message
                 end,
                 Copy = function() return "https://example.com/key" end
             }
         end
     }

 then:

     KeySystem = {
         Title = "My Key System",            -- defaults to the window Title
         Note = "Grab a key from the link.", -- optional body text
         SaveKey = true,                     -- default true, saves to RUI/key.txt
         API = {
             { Title = "Demo", Desc = "Click to copy link", Type = "demo" }
         }
     }

 The gate blocks ALL input (movement, window keybinds, other UI) until a key
 passes. It tries every API entry in order, auto-fills a saved key, and closes
 on success. Only entries whose Type is registered are listed. With 2+ entries
 it becomes a dropdown; with 1 it is a copy button.

 To make the rest of your script wait:
     while not RUI:HasKey() do task.wait(0.1) end
 HasKey only checks getgenv().SCRIPT_KEY, so your Verify must set it.

 11) GOTCHAS
 --------------------------------------------------------------------------
 - Lazy tabs: elements exist only after the tab is first opened.
 - Create* returns a handle with Get/Set for toggles, sliders, dropdowns, inputs and keybinds.
 - Callback errors are swallowed unless RUI.Debug = true.
 - The floating FAB is touch-device only. Tap toggles the UI. It is draggable
   and its position persists in RUI/fab.cfg.
 - RightShift toggles the window, Escape hides it, both respect Lock.
 - Custom tabs must set tabObj.ContentRoot to a CanvasGroup, otherwise the
   tab can never be shown.
 - AddTheme keys are Color3 only; partial tables are merged.
 - An unknown icon name renders nothing. RUI:GetIcons() lists what exists.
 - The key gate owns the screen for its window. One window, one gate; don't
   stack a second gate on top unless the first one has closed.

 12) MINIMAL BOILERPLATE
 --------------------------------------------------------------------------
 local RUI = loadstring(readfile("rui.lua"))()
 local W = RUI:CreateWindow({ Title = "My Script", ConfigScope = "MyScript" })
 local S = W:CreateTab("Main"):CreateSection("Main")
 S:CreateToggle("Enabled", false, function(v) print(v) end, "enabled")
 S:CreateButton("Run", function() print("ran") end, "Accent")
===============================================================================
]==]

-- RUI demo - every public path in the lib, one tab per concern.
-- run it in an executor with rui.lua saved next to it. everything here is a
-- no-op unless u click it, so its safe to poke around in a live game.

-- ============ load ============
-- local file only, no url: the cached raw github build lags way behind the
-- real file, so testing off a path keeps this on whatever u just saved
local RUI_PATH = "rui.lua"
local RUI = nil
if isfile and readfile then
    pcall(function()
        if isfile(RUI_PATH) then
            RUI = loadstring(readfile(RUI_PATH))()
        end
    end)
end
if not RUI then
    error("[demo] cant read " .. RUI_PATH .. ", put it in ur executor workspace", 0)
end

-- errors used to vanish, this makes em pop up so u can see em
RUI.Debug = true

-- ============ key system ============
-- flip this to true to try the key gate. the fake service below accepts
-- "letmein", sets getgenv().SCRIPT_KEY, and the gate closes. the rest of this
-- demo does not wait on the key, so u can see the gate without losing the ui.
local USE_KEY_GATE = false

-- services have to be registered before CreateWindow because the gate only
-- lists entries whose Type exists at build time
RUI.Services.demo = {
    Name = "Demo",
    New = function()
        return {
            Verify = function(key)
                if key == "letmein" then
                    getgenv().SCRIPT_KEY = key
                    return true, "Key valid"
                end
                return false, "Wrong key, try letmein"
            end,
            Copy = function()
                return "https://example.com/get-key"
            end
        }
    end
}

-- ============ window ============
-- every option rui reads, all at once
local Window = RUI:CreateWindow({
    Title = "RUI Demo",
    Size = UDim2.new(0, 620, 0, 440),

    -- bottom right corner grip, defaults to true anyway
    Resizable = true,

    -- configs for this script land in RUI/RUIDemo/Configs instead of the
    -- shared RUI/Configs, so a second demo copy keeps its own setups
    ConfigScope = "RUIDemo",

    -- drop a name in here and it loads that config on startup
    -- Config = "Demo",

    -- the optional key gate. off by default so the demo opens instantly
    KeySystem = USE_KEY_GATE and {
        Title = "RUI Key System",
        Note = "Demo gate. The key is letmein.",
        SaveKey = true,
        API = {
            { Title = "Demo", Desc = "Click to copy link", Type = "demo" }
        }
    } or nil,
})

Window:SetScriptInfo(
    "RUI Demo\n\n" ..
    "One tab per concern. Elements = every Create* call. Dialogs = alert, " ..
    "confirm, prompt and modal, with icons and a text box. Configs = the " ..
    "per-script folder and save/load/rename.\n\n" ..
    "Tabs are lazy - a tab is built the first time u open it, so if something " ..
    "looks empty just click the tab and give it a sec."
)

-- ============ elements ============
-- every Create* call the lib ships, with the values each callback gets
local el = Window:CreateTab("Elements", 10, nil, "list")

-- one table the state dump button reads, so u can see a callback value without
-- hunting through the console
local seen = {}
local function note(kind, name, value)
    seen[kind .. ": " .. name] = tostring(value)
    RUI:Notify(kind, name .. " -> " .. tostring(value), 2)
end

local btnSec = el:CreateSection("Buttons", "bolt")
btnSec:CreateLabel("Variants", "nil/Default, Accent and Danger. the trailing arg is the glyph", "info")
btnSec:CreateButton("Default", function()
    note("Button", "Default", "fired")
end, "Default", "star")
btnSec:CreateButton("Accent", function()
    note("Button", "Accent", "fired")
end, "Accent", "check")
btnSec:CreateButton("Danger", function()
    note("Button", "Danger", "fired")
end, "Danger", "triangle-alert")

-- the table form is the same call, just readable once a button takes options
btnSec:CreateButton({
    Name = "With description",
    Desc = "second line under the name",
    Icon = "file-text",
    Callback = function() note("Button", "With description", "fired") end
})

local labelSec = el:CreateSection("Labels", "info")
labelSec:CreateLabel("Just a label", "no state, nothing gets saved for these", "info")
labelSec:CreateDivider()
labelSec:CreateLabel("Second block", "a divider is the only separator the rows need", "minus")

local toggleSec = el:CreateSection("Toggles", "toggle-right")
for _, name in ipairs({"Toggle A", "Toggle B", "Toggle C"}) do
    -- explicit flags keep configs stable even if the order changes later
    toggleSec:CreateToggle(name, false, function(val)
        note("Toggle", name, val)
    end, "demo.toggle." .. name:gsub(" ", ""), "toggle-right")
end

-- a slider takes ints and negatives, the step is derived from the range
local sliderSec = el:CreateSection("Sliders", "sliders-horizontal")
for _, def in ipairs({{ "Integer", 0, 100, 50 }, { "Negative", -50, 50, 0 }, { "Small range", 1, 5, 1 }}) do
    local name = def[1]
    sliderSec:CreateSlider(name, def[2], def[3], def[4], function(val)
        note("Slider", name, val)
    end, "demo.slider." .. name:gsub(" ", ""), "sliders-horizontal")
end

local inputSec = el:CreateSection("Inputs", "text")
inputSec:CreateInput("Plain text", "hello", "type something", function(val)
    note("Input", "Plain text", val)
end, "demo.input.text", "text")
inputSec:CreateInput("Empty by default", "", "nothing here yet", function(val)
    note("Input", "Empty by default", val)
end, "demo.input.empty", "hash")

local dropSec = el:CreateSection("Dropdowns", "list")
dropSec:CreateDropdown("Pick one", {"Alpha", "Beta", "Gamma", "Delta"}, "Alpha", function(val)
    note("Dropdown", "Pick one", val)
end, "demo.drop.pick", "list")
-- SetItems swaps the list at runtime, keepValue=true keeps the current choice
local growList = dropSec:CreateDropdown("Grows at runtime", {"One", "Two", "Three"}, "One", function(val)
    note("Dropdown", "Grows at runtime", val)
end, "demo.drop.grow", "list")
local growCount = 3
dropSec:CreateButton("Add an item", function()
    growCount = growCount + 1
    local items = {}
    for i = 1, growCount do
        table.insert(items, "Item " .. i)
    end
    growList:SetItems(items, true)
    note("Dropdown", "list size", growCount)
end, "Default", "plus")

local bindSec = el:CreateSection("Keybinds", "keyboard")
-- click the box, press a key. escape cancels the capture
bindSec:CreateKeybind("Demo bind", Enum.KeyCode.F5, function(key)
    note("Keybind", "Demo bind", key.Name)
end, "demo.bind", "keyboard")

-- two controls, one flag, one callback: the lib syncs them for u
local mirrorSec = el:CreateSection("Shared flag", "copy")
mirrorSec:CreateLabel("Synced controls", "both toggles carry demo.quick, so they move together")
local quickMain = mirrorSec:CreateToggle({
    Name = "Quick actions",
    Default = false,
    Flag = "demo.quick",
    Icon = "zap",
    Callback = function(val) note("Shared flag", "demo.quick", val) end
})
mirrorSec:CreateToggle({
    Name = "Mirror control",
    Default = false,
    Flag = "demo.quick",
    Icon = "copy",
    Callback = function(val) note("Shared flag", "demo.quick", val) end
})
mirrorSec:CreateButton({
    Name = "Flip via handle",
    Desc = "quickMain:Set(not quickMain:Get())",
    Icon = "refresh-cw",
    Callback = function() quickMain:Set(not quickMain:Get()) end
})

local dumpSec = el:CreateSection("State", "activity")
dumpSec:CreateLabel("Captured values", "everything the callbacks above have seen this session")
dumpSec:CreateButton("Dump to console", function()
    local keys = {}
    for k in pairs(seen) do table.insert(keys, k) end
    table.sort(keys)
    for _, k in ipairs(keys) do
        print("[demo] " .. k .. " = " .. seen[k])
    end
    RUI:Notify("State", #keys == 0 and "nothing touched yet" or (#keys .. " values printed"), 4)
end, "Accent", "file-text")

-- ============ dialogs ============
-- the whole dialog api. every entry point is on the library table, so any
-- script that loads rui can raise one: getgenv().RUI:Confirm(...)
local dlg = Window:CreateTab("Dialogs", 20, nil, "message-square")

local baseSec = dlg:CreateSection("Alert", "info")
baseSec:CreateLabel("RUI:Alert(title, content[, opts])", "one button, no callback")
baseSec:CreateButton("Plain", function()
    RUI:Alert("Just so u know", "This is the alert style. One button and it goes away.")
end, "Default", "info")
baseSec:CreateButton("Custom icon + label", function()
    RUI:Alert("Saved", "The header icon, the button text and its glyph are all options.", {
        Icon = "shield-check",
        Confirm = "Nice",
        ConfirmIcon = "check"
    })
end, "Accent", "shield-check")

local askSec = dlg:CreateSection("Confirm", "circle-alert")
askSec:CreateLabel("RUI:Confirm(title, content, onConfirm[, opts])", "clicking outside or Cancel never runs the callback")
askSec:CreateButton("Confirm", function()
    RUI:Confirm("Are u sure?", "Yes runs the callback, Cancel and clicking outside do not.", function()
        RUI:Notify("Confirm", "callback ran", 2)
    end)
end, "Default", "check")
askSec:CreateButton("Danger + icons", function()
    RUI:Confirm("Destroy UI?", "Everything the lib made goes away. Re-execute the demo to get it back.", function()
        RUI:Notify("Confirm", "danger action ran", 2)
    end, {
        Icon = "triangle-alert",
        Confirm = "Destroy",
        ConfirmIcon = "trash-2",
        Cancel = "Keep it",
        CancelIcon = "x",
        Danger = true
    })
end, "Danger", "trash-2")

local promptSec = dlg:CreateSection("Prompt - one text box", "pencil")
promptSec:CreateLabel("RUI:Prompt{ ... }", "Title, Content, Icon, Text, Placeholder, FieldIcon, FieldMax")
promptSec:CreateLabel("Enter accepts, clicking outside cancels", "the value is read before the card closes and passed to OnConfirm")
promptSec:CreateButton("Rename style", function()
    RUI:Prompt({
        Title = "Rename Config",
        Icon = "pencil",
        Content = "New name for \"123\".",
        Text = "123",
        FieldMax = 16,
        Confirm = "Rename",
        ConfirmIcon = "check",
        OnConfirm = function(value)
            RUI:Notify("Prompt", "got \"" .. tostring(value) .. "\", " .. #tostring(value) .. " chars", 4)
        end
    })
end, "Accent", "pencil")
promptSec:CreateButton("Empty + placeholder", function()
    RUI:Prompt({
        Title = "Name this setup",
        Content = "Saved under the folder this script owns.",
        Placeholder = "e.g. main, pvp, farm",
        FieldIcon = "file-text",
        Confirm = "Save",
        ConfirmIcon = "save",
        OnConfirm = function(value)
            RUI:SaveConfig(value)
            RUI:Notify("Prompt", "SaveConfig(\"" .. tostring(value) .. "\")", 4)
        end
    })
end, "Default", "save")
promptSec:CreateButton("No cancel button", function()
    RUI:Prompt({
        Title = "Required",
        Content = "Cancel = false, so the box is the only way out.",
        Cancel = false,
        Placeholder = "type anything",
        Confirm = "Done",
        CloseOnClickOutside = false,
        OnConfirm = function(value)
            RUI:Notify("Prompt", "accepted \"" .. tostring(value) .. "\"", 3)
        end
    })
end, "Default", "lock")

local iconSec = dlg:CreateSection("Icons", "image")
iconSec:CreateLabel("Any icon slot takes the same references", "header, confirm, cancel, text box glyph")
iconSec:CreateButton("Name from GetIcons()", function()
    RUI:Alert("Name lookup", "Icon = \"gift\" resolves through the built in table.", { Icon = "gift" })
end, "Default", "gift")
iconSec:CreateButton("Raw asset id", function()
    -- the resolved id is what a name maps to anyway, so this is the escape hatch
    -- for an icon the lib has never heard of
    local id = RUI:GetIcon("sparkles")
    RUI:Alert("Raw asset id", "Icon = " .. id .. "\npassed straight through to imageId.", { Icon = id })
end, "Default", "sparkles")
iconSec:CreateButton("Image url", function()
    RUI:Alert("Image url", "An http(s) url is passed through too. A dead link just renders blank, no error.", {
        Icon = "https://tr.rbxcdn.com/180DAY-ea2a118d31f4d70a43d63774e60c2e40/768/432/Image/Webp/noFilter"
    })
end, "Default", "link")
iconSec:CreateButton("Sheet table", function()
    -- {Image, Offset, Size} is for a sprite sheet. a plain square icon needs
    -- only Image, so Offset/Size stay out of it
    RUI:Alert("Sheet table", "Icon = { Image = id } works for a whole-image icon; add Offset and Size to crop a sheet.", {
        Icon = { Image = RUI:GetIcon("check") }
    })
end, "Default", "layout-grid")

local modalSec = dlg:CreateSection("Modal - full control", "layout-grid")
modalSec:CreateLabel("RUI:Modal{ ... }", "everything above is a preset over this")
modalSec:CreateButton("Form with a field", function()
    RUI:Modal({
        Title = "Save Setup",
        Icon = "save",
        Content = "The field is read when the confirm button is pressed.",
        Field = {
            Text = "Demo",
            Placeholder = "config name",
            Icon = "file-text",
            MaxLength = 24
        },
        Confirm = "Save",
        ConfirmIcon = "save",
        Cancel = "Cancel",
        CancelIcon = "x",
        OnConfirm = function(value)
            RUI:Notify("Modal", "field value: \"" .. tostring(value) .. "\"", 4)
        end
    })
end, "Accent", "save")
modalSec:CreateButton("Long body", function()
    RUI:Alert("Wrapping", "This body is long so u can see the card grow with it and keep the buttons stuck to the bottom instead of letting them drift away. Lorem ipsum dolor sit amet, consectetur adipiscing elit, sed do eiusmod tempor incididunt ut labore et dolore magna aliqua.")
end, "Default", "file-text")
modalSec:CreateButton("No outside close", function()
    RUI:Modal({
        Title = "Forced choice",
        Content = "Clicking outside will not close this one. Only the button does.",
        Confirm = "Got it",
        CloseOnClickOutside = false,
        OnConfirm = function()
            RUI:Notify("Modal", "closed via button", 2)
        end
    })
end, "Default", "lock")
modalSec:CreateButton("Paged modal", function()
    RUI:Modal({
        Title = "Custom Pages",
        Icon = "list",
        Width = 400,
        Next = "Continue",
        Finish = "Ok cool",
        Cancel = false,
        Pages = {
            { Title = "First", Icon = "info", Content = "Cancel = false removes the close button on this one.", Footer = "Next renames nothing, it is the default" },
            { Title = "Second", Icon = "check", Content = "The last page renames its button via opts.Finish." }
        },
        OnConfirm = function()
            RUI:Notify("Modal", "paged modal done", 2)
        end
    })
end, "Default", "list")
modalSec:CreateButton("Onboarding (3 pages)", function()
    RUI:Onboarding("Welcome to RUI", {
        {
            Title = "Script Info",
            Icon = "file-text",
            Content = "page 1 of 3. this is where u'd put the script name, version and a short pitch.",
            Bullets = {"name, version, author", "one line on what it does", "support link if u have one"},
            Footer = "use Next, Back, the arrow keys or the dots"
        },
        {
            Title = "What's New",
            Icon = "sparkles",
            Content = "page 2 of 3. changelog goes here, newest first.",
            Bullets = {"per script config folders", "dialogs take any icon", "text field in the dialog"},
            OnEnter = function() print("[demo] entered the whats new page") end
        },
        {
            Title = "Before U Go",
            Icon = "check",
            Content = "page 3 of 3. anything u want them to read last, then Finish runs the callback.",
            Footer = "the Settings tab has all the switches"
        }
    }, function()
        RUI:Notify("Onboarding", "finished all 3 pages", 3)
    end)
end, "Accent", "sparkles")

-- ============ configs ============
-- configs are per script, never per window title. this demo asked for
-- ConfigScope = "RUIDemo", so it writes to RUI/RUIDemo/Configs and never
-- touches another script's folder
local cfg = Window:CreateTab("Configs", 30, nil, "folder")

local scopeSec = cfg:CreateSection("Scope", "hard-drive")
scopeSec:CreateLabel("This script's folder", "every load, save and rename here stays inside it")
scopeSec:CreateLabel(RUI:GetConfigFolder(), "read it live with RUI:GetConfigFolder()", "folder")
scopeSec:CreateLabel("owner.json / auto.json", "claim file for auto-detected scopes, star for the config that runs on start", "file-text")

local scopeName = "RUIDemo"
scopeSec:CreateInput("Scope name", "RUIDemo", "one path segment", function(val)
    scopeName = val
end, nil, "tag")
scopeSec:CreateButton("Apply scope", function()
    local folder = RUI:SetConfigScope(scopeName)
    RUI:Notify("Configs", "now writing to " .. tostring(folder), 4)
    print("[demo] config scope -> " .. tostring(folder) .. " (scope " .. tostring(RUI:GetConfigScope()) .. ")")
end, "Accent", "check")
scopeSec:CreateButton("Back to RUI/Configs", function()
    local folder = RUI:SetConfigScope(nil)
    RUI:Notify("Configs", "shared folder: " .. tostring(folder), 4)
end, "Default", "folder")
scopeSec:CreateButton("Print folder + listing", function()
    local folder = RUI:GetConfigFolder()
    local names = RUI:GetConfigs()
    print("[demo] folder: " .. tostring(folder))
    print("[demo] configs: " .. (#names == 0 and "none" or table.concat(names, ", ")))
    RUI:Notify("Configs", tostring(folder) .. " - " .. (#names == 0 and "nothing saved" or (#names .. " saved")), 5)
end, "Default", "list")

local saveSec = cfg:CreateSection("Save / Load", "save")
saveSec:CreateLabel("RUI:SaveConfig / LoadConfig / DeleteConfig / RenameConfig", "flags, theme, layout and open tab in one file")
local cfgName = "Demo"
saveSec:CreateInput("Config name", "Demo", "Demo", function(val)
    cfgName = val
end, nil, "file-text")
saveSec:CreateButton("Save", function()
    RUI:SaveConfig(cfgName)
end, "Accent", "save")
saveSec:CreateButton("Load", function()
    RUI:LoadConfig(cfgName)
end, "Default", "rotate-cw")
saveSec:CreateButton("Rename by prompt", function()
    RUI:Prompt({
        Title = "Rename Config",
        Icon = "pencil",
        Content = "New name for \"" .. tostring(cfgName) .. "\".",
        Text = tostring(cfgName),
        FieldMax = 40,
        Confirm = "Rename",
        ConfirmIcon = "check",
        OnConfirm = function(value)
            if RUI:RenameConfig(cfgName, value) then
                cfgName = value
            end
        end
    })
end, "Default", "pencil")
saveSec:CreateButton("Delete", function()
    RUI:Confirm("Delete \"" .. tostring(cfgName) .. "\"?", "Gone for good. This one is wired to Danger.", function()
        RUI:DeleteConfig(cfgName)
    end, { Icon = "trash-2", Confirm = "Delete", ConfirmIcon = "trash-2", Danger = true })
end, "Danger", "trash-2")
saveSec:CreateButton("List configs", function()
    local names = RUI:GetConfigs()
    print("[demo] " .. tostring(RUI:GetConfigFolder()) .. " -> " .. (#names == 0 and "empty" or table.concat(names, ", ")))
    RUI:Notify("Configs", #names == 0 and "nothing saved yet" or table.concat(names, ", "), 5)
end, "Default", "list")

local autoSec = cfg:CreateSection("Auto-load", "star")
autoSec:CreateLabel("SetAutoConfig / GetAutoConfig", "the starred config of a folder runs by itself when that window is made")
autoSec:CreateLabel("auto.json", "written beside the configs, one per folder, never inherited by another script", "file-text")
autoSec:CreateButton("Star this name", function()
    if RUI:SetAutoConfig(cfgName) then
        RUI:Notify("Configs", "\"" .. tostring(cfgName) .. "\" runs on the next start", 4)
    end
end, "Accent", "star")
autoSec:CreateButton("Clear star", function()
    RUI:SetAutoConfig(nil)
end, "Default", "star-off")
autoSec:CreateButton("Print star", function()
    print("[demo] auto config: " .. tostring(RUI:GetAutoConfig()) .. " in " .. tostring(RUI:GetConfigFolder()))
end, "Default", "list")

local resetSec = cfg:CreateSection("Reset", "rotate-ccw")
resetSec:CreateLabel("RUI:ResetAll()", "every flag back to the default it was declared with")
resetSec:CreateButton("Reset every flag", function()
    RUI:Confirm("Reset flags?", "The current values are dropped. Saved configs are untouched.", function()
        RUI:ResetAll()
    end, { Icon = "rotate-ccw", Confirm = "Reset", ConfirmIcon = "rotate-ccw" })
end, "Default", "rotate-ccw")
resetSec:CreateLabel("The built in Config tab", "order 102 - save card, picker list, Load, Star, Rename and Delete under it")

-- ============ themes ============
local themeTab = Window:CreateTab("Themes", 40, nil, "palette")
local themeSec = themeTab:CreateSection("Presets", "palette")
themeSec:CreateLabel("RUI:SetTheme(name)", "returns the name, or false if the theme is unknown")
for _, name in ipairs(RUI:GetThemes()) do
    themeSec:CreateButton(name, function()
        local got = RUI:SetTheme(name)
        RUI:Notify("Theme", "now on " .. tostring(got), 2)
    end, nil, "palette")
end

local addSec = themeTab:CreateSection("Custom", "plus")
addSec:CreateLabel("RUI:AddTheme(name, table)", "Color3 values only, merged over the active theme")
addSec:CreateButton("Add full theme (Neon)", function()
    local added = RUI:AddTheme("Neon", {
        Background = Color3.fromRGB(8, 4, 24),
        Container = Color3.fromRGB(18, 8, 40),
        Section = Color3.fromRGB(13, 6, 32),
        Border = Color3.fromRGB(70, 30, 120),
        Accent = Color3.fromRGB(0, 255, 170),
        Text = Color3.fromRGB(240, 255, 250),
        SubText = Color3.fromRGB(150, 180, 175),
        Hover = Color3.fromRGB(28, 14, 56),
        Click = Color3.fromRGB(10, 4, 24),
        Notification = Color3.fromRGB(20, 10, 44),
        Shadow = Color3.new(0, 0, 0)
    })
    if added then
        RUI:SetTheme("Neon")
        RUI:Notify("Theme", "added Neon and switched to it", 3)
    else
        RUI:Notify("Theme", "AddTheme wanted a table", 3)
    end
end, "Accent", "plus")
addSec:CreateButton("Add partial theme (Accent only)", function()
    -- partial tables merge over whatever theme is active right now
    local added = RUI:AddTheme("Amber", { Accent = Color3.fromRGB(255, 190, 70) })
    if added then
        RUI:SetTheme("Amber")
        RUI:Notify("Theme", "Amber only set Accent, the rest came from the previous theme", 4)
    end
end, "Default", "paintbrush")
addSec:CreateButton("Rejected by AddTheme (bad value)", function()
    -- shows the guard: a non Color3 value is refused, nothing is half applied
    local added = RUI:AddTheme("Broken", { Accent = "not a color" })
    RUI:Notify("Theme", "AddTheme returned " .. tostring(added), 3)
end, "Danger", "circle-x")
addSec:CreateDivider()
addSec:CreateButton("Print current theme", function()
    print("[demo] theme: " .. tostring(RUI:GetCurrentTheme()))
    RUI:Notify("Theme", "current: " .. tostring(RUI:GetCurrentTheme()), 3)
end, "Default", "info")

-- ============ window ============
local winTab = Window:CreateTab("Window", 50, nil, "monitor")
local titleSec = winTab:CreateSection("Title", "text")
local newTitle = "RUI Demo"
titleSec:CreateInput("Title text", "RUI Demo", "RUI Demo", function(val)
    newTitle = val
end, nil, "text")
titleSec:CreateButton("Apply title", function()
    Window:SetTitle(newTitle)
end, "Accent", "check")

local visSec = winTab:CreateSection("Visibility", "eye")
visSec:CreateLabel("RightShift toggles, Escape hides", "both respect Lock")
visSec:CreateButton("Toggle window", function() Window:Toggle() end, "Default", "eye-off")
visSec:CreateButton("Lock", function()
    Window:Lock()
    RUI:Notify("Window", "locked - close, drag, min, max and escape are frozen", 3)
end, "Default", "lock")
visSec:CreateButton("Unlock", function()
    Window:Unlock()
    RUI:Notify("Window", "unlocked", 2)
end, "Default", "lock-open")

local loadSec = winTab:CreateSection("Loading intro", "rotate-cw")
loadSec:CreateLabel("Replay the window loading strip", "demo-only fake run, real assets already cached")
local replayBusy = false
loadSec:CreateButton("Replay loading screen", function()
    if replayBusy then return end
    replayBusy = true
    task.spawn(function()
        local TweenService = game:GetService("TweenService")
        local parent = nil
        pcall(function() parent = game:GetService("CoreGui") end)
        if not parent then parent = game:GetService("Players").LocalPlayer.PlayerGui end

        local gui = Instance.new("ScreenGui")
        gui.Name = "RUI_LoadingDemo"
        gui.ResetOnSpawn = false
        gui.DisplayOrder = 999
        gui.Parent = parent

        local card = Instance.new("CanvasGroup")
        card.Size = UDim2.new(0, 340, 0, 144)
        card.Position = UDim2.new(0.5, 0, 0.5, 0)
        card.AnchorPoint = Vector2.new(0.5, 0.5)
        card.BackgroundColor3 = Color3.fromRGB(13, 20, 34)
        card.BorderSizePixel = 0
        card.GroupTransparency = 0
        card.ClipsDescendants = true
        card.Parent = gui
        local cardCorner = Instance.new("UICorner")
        cardCorner.CornerRadius = UDim.new(0, 12)
        cardCorner.Parent = card
        local cardStroke = Instance.new("UIStroke")
        cardStroke.Thickness = 1
        cardStroke.Color = Color3.fromRGB(38, 52, 78)
        cardStroke.Transparency = 0.5
        cardStroke.Parent = card

        local mark = Instance.new("ImageLabel")
        mark.AnchorPoint = Vector2.new(0.5, 0)
        mark.Position = UDim2.new(0.5, 0, 0, 16)
        mark.Size = UDim2.new(0, 48, 0, 48)
        mark.BackgroundTransparency = 1
        mark.Image = "rbxassetid://135129405125661"
        mark.ScaleType = Enum.ScaleType.Fit
        mark.Parent = card
        local markCorner = Instance.new("UICorner")
        markCorner.CornerRadius = UDim.new(0, 13)
        markCorner.Parent = mark

        local title = Instance.new("TextLabel")
        title.AnchorPoint = Vector2.new(0.5, 0)
        title.Position = UDim2.new(0.5, 0, 0, 72)
        title.Size = UDim2.new(0, 300, 0, 20)
        title.BackgroundTransparency = 1
        title.Text = "FinWare"
        title.Font = Enum.Font.GothamBold
        title.TextSize = 16
        title.TextColor3 = Color3.fromRGB(238, 244, 255)
        title.TextXAlignment = Enum.TextXAlignment.Center
        title.Parent = card

        local track = Instance.new("Frame")
        track.AnchorPoint = Vector2.new(0.5, 0)
        track.Position = UDim2.new(0.5, 0, 0, 100)
        track.Size = UDim2.new(0, 220, 0, 6)
        track.BackgroundColor3 = Color3.fromRGB(20, 30, 48)
        track.BorderSizePixel = 0
        track.Parent = card
        local trackCorner = Instance.new("UICorner")
        trackCorner.CornerRadius = UDim.new(1, 0)
        trackCorner.Parent = track

        local fill = Instance.new("Frame")
        fill.Size = UDim2.new(0, 0, 1, 0)
        fill.BackgroundColor3 = Color3.fromRGB(59, 130, 246)
        fill.BorderSizePixel = 0
        fill.Parent = track
        local fillCorner = Instance.new("UICorner")
        fillCorner.CornerRadius = UDim.new(1, 0)
        fillCorner.Parent = fill

        local status = Instance.new("TextLabel")
        status.AnchorPoint = Vector2.new(0.5, 0)
        status.Position = UDim2.new(0.5, 0, 0, 114)
        status.Size = UDim2.new(0, 300, 0, 14)
        status.BackgroundTransparency = 1
        status.Text = "Loading assets..."
        status.Font = Enum.Font.GothamMedium
        status.TextSize = 11
        status.TextColor3 = Color3.fromRGB(155, 176, 206)
        status.TextXAlignment = Enum.TextXAlignment.Center
        status.Parent = card

        local startedAt = os.clock()
        local duration = 1.8
        local shown = 0
        while true do
            local t = math.clamp((os.clock() - startedAt) / duration, 0, 1)
            local eased = 1 - (1 - t) * (1 - t)
            local pct = math.floor(eased * 100)
            if pct > shown then shown = pct end
            fill.Size = UDim2.new(shown / 100, 0, 1, 0)
            if shown >= 100 then
                break
            elseif shown >= 70 then
                status.Text = "Loading assets..."
            end
            task.wait(0.03)
        end
        local fadeText = TweenService:Create(status, TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {TextTransparency = 1})
        fadeText:Play()
        task.wait(0.13)
        status.Text = "Finishing up..."
        local fadeIn = TweenService:Create(status, TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {TextTransparency = 0})
        fadeIn:Play()
        task.wait(0.2)
        task.wait(0.35)
        local fade = TweenService:Create(card, TweenInfo.new(0.3, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {GroupTransparency = 1})
        fade:Play()
        task.wait(0.35)
        gui:Destroy()
        replayBusy = false
    end)
end, "Accent", "play")

local snapSec = winTab:CreateSection("Layout snapshot", "camera")
snapSec:CreateLabel("Win:CollectConfig() / ApplyConfig(data)", "tab, size and position, without touching flags")
local snapshot = nil
snapSec:CreateButton("Collect", function()
    snapshot = Window:CollectConfig()
    print(string.format("[demo] snapshot: tab=%s size=%dx%d pos=%d,%d", tostring(snapshot.Tab), snapshot.Size[1], snapshot.Size[2], snapshot.Pos[1], snapshot.Pos[2]))
    RUI:Notify("Window", "snapshot taken, press Apply to put it back", 3)
end, "Default", "camera")
snapSec:CreateButton("Apply last snapshot", function()
    if not snapshot then
        RUI:Notify("Window", "collect one first", 3)
        return
    end
    Window:ApplyConfig(snapshot)
end, "Accent", "rotate-ccw")

local killSec = winTab:CreateSection("Unload", "log-out")
killSec:CreateLabel("RUI:Unload()", "destroys every gui and connection the lib owns")
killSec:CreateButton("Unload UI", function()
    RUI:Confirm("Unload?", "Everything the lib made gets destroyed. Re-execute the demo to get it back.", function()
        RUI:Unload()
    end, { Icon = "log-out", Confirm = "Unload", ConfirmIcon = "log-out", Danger = true })
end, "Danger", "log-out")

-- ============ notifications ============
local notifTab = Window:CreateTab("Notifications", 60, nil, "bell")
local nSec = notifTab:CreateSection("Shorthands", "bell")
nSec:CreateLabel("RUI:Notify(title, desc[, seconds])", "default 5s, three on screen at once")
nSec:CreateButton("Plain", function()
    RUI:Notify("Notification", "The default style, five seconds.")
end, "Default", "bell")
nSec:CreateButton("Info", function()
    RUI:NotifyInfo("Info", "kinds pick their own icon", 3)
end, "Default", "info")
nSec:CreateButton("Success", function()
    RUI:NotifySuccess("Saved", "everything went fine", 3)
end, "Default", "circle-check")
nSec:CreateButton("Warning", function()
    RUI:NotifyWarning("Careful", "something looks off", 3)
end, "Default", "triangle-alert")
nSec:CreateButton("Error", function()
    RUI:NotifyError("Failed", "that did not work", 3)
end, "Danger", "circle-x")
nSec:CreateButton("Long (stacks down)", function()
    RUI:NotifyLong("Long notification", "a taller card for text that needs the room", 6)
end, "Default", "file-text")

local n2 = notifTab:CreateSection("Options", "settings-2")
n2:CreateLabel("Custom icon", "fourth arg is the kind, sixth is the icon name")
n2:CreateButton("Custom icon", function()
    RUI:Notify("Icons", "picked from RUI:GetIcon", 4, nil, false, "gift")
end, "Default", "gift")
n2:CreateButton("Table form", function()
    RUI:Notify({
        Title = "Table Form",
        Content = "Title, Content, Duration, Type and Long all as fields.",
        Duration = 5,
        Type = "warning",
        Long = true,
        Icon = "star"
    })
end, "Default", "star")
n2:CreateButton("Queue flood (6 at once)", function()
    for i = 1, 6 do
        RUI:Notify("Queue", "number " .. i .. " - only three render at a time", 4)
    end
end, "Accent", "copy")

-- ============ icons ============
local iconTab = Window:CreateTab("Icons", 70, nil, "image")
local galSec = iconTab:CreateSection("Registry", "image")
galSec:CreateLabel("RUI:GetIcons()", #RUI:GetIcons() .. " names, sorted. pass one as the trailing arg to any CreateX.")
galSec:CreateButton("Print every name", function()
    local names = RUI:GetIcons()
    print("[demo] icons (" .. #names .. "): " .. table.concat(names, ", "))
    RUI:Notify("Icons", #names .. " names printed to console", 3)
end, "Accent", "list")
galSec:CreateButton("Swap an id at runtime", function()
    -- SetIcon rewrites the table entry, so every element using the name follows
    RUI:SetIcon("demo-dot", RUI:GetIcon("circle-dot"))
    RUI:Notify("Icons", "registered demo-dot", 3, nil, false, "demo-dot")
end, "Default", "wand-sparkles")

local findSec = iconTab:CreateSection("Search", "search")
local query = ""
findSec:CreateInput("Name contains", "", "star, arrow, file...", function(val)
    query = val
end, nil, "search")
findSec:CreateButton("Search", function()
    local q = tostring(query):lower()
    local hits = {}
    for _, name in ipairs(RUI:GetIcons()) do
        if q == "" or name:find(q, 1, true) then table.insert(hits, name) end
    end
    print("[demo] icon search \"" .. q .. "\": " .. (#hits == 0 and "none" or table.concat(hits, ", ")))
    local shown = #hits > 12 and (table.concat(hits, ", ", 1, 12) .. " ...") or table.concat(hits, ", ")
    RUI:Notify("Icons", #hits == 0 and "no match" or (#hits .. ": " .. shown), 6, nil, true, "search")
end, "Accent", "search")

local sampleSec = iconTab:CreateSection("Samples", "boxes")
local samples = {
    { "Home", "home" }, { "Server", "server" }, { "Settings", "settings" },
    { "Search", "search" }, { "Refresh", "refresh-cw" }, { "Lock", "lock" },
    { "Star", "star" }, { "Trophy", "trophy" }, { "Target", "target" },
    { "Rocket", "rocket" }, { "Gift", "gift" }, { "Crown", "crown" }
}
for _, s in ipairs(samples) do
    sampleSec:CreateLabel(s[1], nil, s[2])
end

-- ============ hub dialog ============
-- game detail dialog: artwork, script info, one load action and add-ons
local hubTab = Window:CreateTab("Hub", 80, nil, "layout-grid")
local hubSec = hubTab:CreateSection("Game Modal", "gamepad-2")
hubSec:CreateLabel("RUI:GameModal{ ... }", "artwork, script info and load/join. no code preview.", "info")
hubSec:CreateButton({
    Name = "RoChess",
    Desc = "Chess tools - 130878180532794",
    Icon = "crown",
    Callback = function()
        RUI:GameModal({
            Title = "RoChess",
            Name = "RoChess",
            Desc = "Bullet, Blitz and Rapid.",
            Info = "Bullet, Blitz and Rapid, ranked and free to play.",
            Icon = "crown",
            Image = "https://tr.rbxcdn.com/180DAY-ea2a118d31f4d70a43d63774e60c2e40/768/432/Image/Webp/noFilter",
            ScriptTitle = "RoChess - Move Overlay + Auto Play",
            Creator = "RoChess",
            PlaceId = 130878180532794,
            Url = "https://gist.githubusercontent.com/rennbytes/856bccd48f0b535015784a3f6349ee8f/raw/31ce73076243f02dc91735d5941fd00807e67e62/gistfile1.txt",
            Addons = {
                { Name = "Move Overlay", Icon = "wrench", Callback = function() RUI:Notify("Add-on", "Move Overlay is not configured in the demo.", 3) end },
                { Name = "Auto Play", Icon = "wrench", Callback = function() RUI:Notify("Add-on", "Auto Play is not configured in the demo.", 3) end }
            },
            OnLoad = function() RUI:Notify("Hub", "Load would run the gist here.", 3) end
        })
    end
})
hubSec:CreateButton({
    Name = "Minesweeper Duels",
    Desc = "Duels tools - 99793886804887",
    Icon = "target",
    Callback = function()
        RUI:GameModal({
            Title = "Minesweeper Duels",
            Name = "Minesweeper Duels",
            Desc = "Read the board, outplay the opponent.",
            Info = "Read the board, outplay the opponent.",
            Icon = "target",
            ScriptTitle = "Minesweeper Duels - Solver",
            Creator = "Renware",
            PlaceId = 99793886804887,
            Url = "https://gist.githubusercontent.com/rennbytes/e563425ca925a1614a7e391d1ae1089c/raw/2138a0e3c8cb67d221115ff36fc6a21e99b87278/gistfile1.txt",
            Addons = {
                { Name = "Board Reader", Icon = "wrench", Callback = function() RUI:Notify("Add-on", "Board Reader is not configured in the demo.", 3) end },
                { Name = "Quick Reveal", Icon = "wrench", Callback = function() RUI:Notify("Add-on", "Quick Reveal is not configured in the demo.", 3) end }
            },
            OnLoad = function() RUI:Notify("Hub", "Load would run the gist here.", 3) end
        })
    end
})

-- ============ custom tab (raw instances) ============
-- customBuild is the escape hatch for anything the lib doesnt ship. the only
-- contract is: parent your root to `container` and set tabObj.ContentRoot to a
-- CanvasGroup (SelectTab tweens its GroupTransparency). no theme helper here,
-- so this panel uses its own colours and wont follow theme switches.
local customTab = Window:CreateTab("Custom", 90, function(tabObj, container)
    local root = Instance.new("CanvasGroup")
    root.Name = "CustomRoot"
    root.Size = UDim2.new(1, 0, 1, 0)
    root.BackgroundTransparency = 1
    root.BorderSizePixel = 0
    root.Parent = container

    local panel = Instance.new("Frame")
    panel.Name = "Panel"
    panel.Size = UDim2.new(1, -20, 0, 120)
    panel.Position = UDim2.new(0, 10, 0, 6)
    panel.BackgroundColor3 = Color3.fromRGB(14, 16, 28)
    panel.BorderSizePixel = 0
    panel.Parent = root

    local corner = Instance.new("UICorner")
    corner.CornerRadius = UDim.new(0, 6)
    corner.Parent = panel

    local stroke = Instance.new("UIStroke")
    stroke.Color = Color3.fromRGB(35, 40, 60)
    stroke.Thickness = 1
    stroke.Transparency = 0.5
    stroke.Parent = panel

    local title = Instance.new("TextLabel")
    title.Size = UDim2.new(1, -28, 0, 22)
    title.Position = UDim2.new(0, 14, 0, 14)
    title.BackgroundTransparency = 1
    title.Text = "Raw Instances"
    title.Font = Enum.Font.GothamBold
    title.TextSize = 14
    title.TextColor3 = Color3.fromRGB(255, 255, 255)
    title.TextXAlignment = Enum.TextXAlignment.Left
    title.Parent = panel

    local desc = Instance.new("TextLabel")
    desc.Size = UDim2.new(1, -28, 0, 16)
    desc.Position = UDim2.new(0, 14, 0, 40)
    desc.BackgroundTransparency = 1
    desc.Text = "Instance.new UI parented into this tab"
    desc.Font = Enum.Font.GothamMedium
    desc.TextSize = 12
    desc.TextColor3 = Color3.fromRGB(170, 185, 210)
    desc.TextXAlignment = Enum.TextXAlignment.Left
    desc.Parent = panel

    local btn = Instance.new("TextButton")
    btn.Size = UDim2.new(0, 140, 0, 32)
    btn.Position = UDim2.new(0, 14, 0, 68)
    btn.BackgroundColor3 = Color3.fromRGB(70, 150, 255)
    btn.BorderSizePixel = 0
    btn.Text = "Click me"
    btn.Font = Enum.Font.GothamMedium
    btn.TextSize = 13
    btn.TextColor3 = Color3.fromRGB(10, 12, 22)
    btn.AutoButtonColor = false
    btn.Parent = panel

    local btnCorner = Instance.new("UICorner")
    btnCorner.CornerRadius = UDim.new(0, 6)
    btnCorner.Parent = btn

    local clicks = 0
    btn.MouseButton1Click:Connect(function()
        clicks = clicks + 1
        btn.Text = "Clicked " .. clicks
        RUI:Notify("Custom", "raw instance button fired", 2)
    end)

    tabObj.ContentRoot = root
end, "wand-sparkles")

-- ============ guide ============
-- the cheat sheet in the ui. the long version is the comment block at the top
-- of this file, which is what an agent should read first.
local guide = Window:CreateTab("Guide", 95, nil, "file-text")

local loadSec = guide:CreateSection("Load", "download")
loadSec:CreateLabel("RUI = loadstring(readfile(\"rui.lua\"))()")
loadSec:CreateLabel("Reuse: _G.RUI or getgenv().RUI")
loadSec:CreateLabel("RUI.Debug = true", "callback errors become notifications")

local winGuide = guide:CreateSection("Window", "monitor")
winGuide:CreateLabel("RUI:CreateWindow({ Title, Size, Resizable, Config, ConfigScope, KeySystem })")
winGuide:CreateLabel("Win:CreateTab(name[, order[, customBuild[, icon]]])")
winGuide:CreateLabel("Pinned: Home 1, Servers 100, Customize 101", "then Config 102, Settings 103, About 104")
winGuide:CreateLabel("Your tabs start at order 10", "between Home and Servers")

local elGuide = guide:CreateSection("Elements", "boxes")
elGuide:CreateLabel("Sec:CreateButton(name, cb[, 'Accent' | 'Danger'][, icon])")
elGuide:CreateLabel("Sec:CreateLabel(title[, desc][, icon])   Sec:CreateDivider()")
elGuide:CreateLabel("Sec:CreateToggle(name, default, cb[, flag][, icon])")
elGuide:CreateLabel("Sec:CreateSlider(name, min, max, default, cb[, flag][, icon])")
elGuide:CreateLabel("Sec:CreateDropdown(name, items, default, cb[, flag][, icon])")
elGuide:CreateLabel("Sec:CreateInput(name, default, placeholder, cb[, flag][, icon])")
elGuide:CreateLabel("Sec:CreateKeybind(name, Enum.KeyCode.X, cb[, flag][, icon])")
elGuide:CreateLabel("Create* returns a handle", "handle:Get() / handle:Set(value), dropdown:SetItems()", "star")

local dlgGuide = guide:CreateSection("Dialogs", "message-square")
dlgGuide:CreateLabel("RUI:Alert(title, content[, opts])", "opts: Icon, Confirm, ConfirmIcon, Width")
dlgGuide:CreateLabel("RUI:Confirm(title, content, cb[, opts])", "Icon, Confirm, ConfirmIcon, Cancel, CancelIcon, Danger")
dlgGuide:CreateLabel("RUI:Prompt{ Title, Content, Text, Placeholder }", "FieldIcon, FieldMax, Confirm, Cancel, OnConfirm(value)")
dlgGuide:CreateLabel("RUI:Modal{ Field = { Text, Placeholder, Icon, MaxLength } }", "Pages = {} for a wizard, Cancel = false to hide it")
dlgGuide:CreateLabel("Icons: name, AddIcons name, rbxassetid://", "http url, or { Image, Offset, Size } for a sheet", "image")

local cfgGuide = guide:CreateSection("Configs", "folder")
cfgGuide:CreateLabel("RUI/<scope>/Configs/<name>.cfg", "one folder per script. same name twice -> owner.json, then -2")
cfgGuide:CreateLabel("Scope: ConfigScope, then getgenv().RUI_CONFIG_SCOPE", "then the calling script name, then its chunk name. the Title is never used")
cfgGuide:CreateLabel("RUI:GetConfigFolder() / GetConfigScope() / SetConfigScope(name)")
cfgGuide:CreateLabel("RUI:SetAutoConfig(name) / GetAutoConfig()", "a starred config runs by itself when its window is made")
cfgGuide:CreateLabel("SaveConfig / LoadConfig / DeleteConfig / RenameConfig / GetConfigs")
cfgGuide:CreateLabel("ResetAll()", "every flag back to its default", "rotate-ccw")

local libGuide = guide:CreateSection("Library", "library")
libGuide:CreateLabel("RUI:Notify / NotifyInfo / NotifySuccess / NotifyWarning / NotifyError")
libGuide:CreateLabel("RUI:SetTheme / GetThemes / GetCurrentTheme / AddTheme")
libGuide:CreateLabel("RUI:GetIcons() / GetIcon(name) / SetIcon / AddIcons")
libGuide:CreateLabel("RUI:Unload() / GetWindow() / HasKey() / WaitForKey()")
libGuide:CreateLabel("RUI:GameModal{ ... }", "artwork, script info, add-ons", "layout-grid")
libGuide:CreateLabel("RUI:Onboarding(title, pages, onFinish)", "paged welcome card", "sparkles")

local ruleSec = guide:CreateSection("Rules", "shield-check")
ruleSec:CreateLabel("Tabs build on first open", "lazy, dont poke instances early")
ruleSec:CreateLabel("Pass a flag if configs matter", "auto flags are positional")
ruleSec:CreateLabel("Callbacks run through pcall", "RUI.Debug shows the errors")
ruleSec:CreateLabel("FAB is touch-only", "tap toggles, drag moves, position saved")
ruleSec:CreateLabel("RightShift toggles, Escape hides")
ruleSec:CreateLabel("Custom tabs need a CanvasGroup", "tabObj.ContentRoot = canvas")
ruleSec:CreateLabel("An unknown icon draws nothing", "RUI:GetIcons() lists what exists")

-- ============ startup ============
-- library state that doesnt need a click to check
RUI:Notify("RUI Demo", "Loaded. 6 built-in tabs + 10 demo tabs.", 4)

local cfgNames = RUI:GetConfigs()
print("[RUI Demo] ready")
print("  build:      v2.9")
print("  window:     " .. tostring(RUI:GetWindow() ~= nil))
print("  tabs:       " .. tostring(#Window.Tabs))
print("  config dir: " .. tostring(RUI:GetConfigFolder()) .. " (scope " .. tostring(RUI:GetConfigScope()) .. ")")
print("  configs:    " .. (#cfgNames == 0 and "none" or table.concat(cfgNames, ", ")))
print("  themes:     " .. table.concat(RUI:GetThemes(), ", "))
print("  icons:      " .. tostring(#RUI:GetIcons()))
print("  key gate:   " .. tostring(USE_KEY_GATE))
print("  key valid:  " .. tostring(RUI:HasKey()))