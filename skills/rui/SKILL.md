---
name: rui-library
description: >
  Build Roblox executor UIs with RUI (FinWare's UI library): windows, tabs,
  sections, toggles/sliders/dropdowns/inputs/keybinds, notifications, dialogs,
  themes, saved configs and an optional key gate. Use whenever a Luau script
  needs a user interface for a Roblox executor, or when debugging RUI behavior.
---

# RUI Library

Single-file Luau UI library for Roblox executors. No dependencies, no build step.

## Loading it (always use this raw URL)

```lua
local RUI = loadstring(game:HttpGet("https://raw.githubusercontent.com/rennbytes/RUI-Library-Framework/main/rui.lua"))()
```

Executor-local file instead:

```lua
local RUI = loadstring(readfile("rui.lua"))()
```

If you re-execute a script, RUI cleans the previous instance itself
(`_G.__RUI_Cleanup`); call `RUI:Unload()` when you want it gone for real.

## Minimal boilerplate

```lua
local RUI = loadstring(game:HttpGet("https://raw.githubusercontent.com/rennbytes/RUI-Library-Framework/main/rui.lua"))()

local Win = RUI:CreateWindow({ Title = "My Script", ConfigScope = "MyScript" })
local Sec = Win:CreateTab("Main", 10, nil, "home"):CreateSection("Settings", "settings-2")

Sec:CreateButton({ Name = "Click me", Desc = "Runs a callback", Icon = "mouse-pointer-click",
    Callback = function() RUI:Notify("Button", "Clicked.", 3) end })

local Tgl = Sec:CreateToggle({ Name = "Example", Default = false, Flag = "example.toggle",
    Icon = "zap", Callback = function(v) print(v) end })
Tgl:Set(true)   -- handle API
print(Tgl:Get())
```

## Core API

- `RUI:CreateWindow(opts)` - `Title`, `Size`, `ConfigScope`, `KeySystem`, `Resizable`, `Config`.
- `Win:CreateTab(name, layoutOrder, customBuild, iconName)` - tabs are LAZY: contents
  exist after the tab is first opened. `customBuild(tabObj, container)` must set
  `tabObj.ContentRoot` to a CanvasGroup.
- `Tab:CreateSection(name, iconName)` returns a section with element creators.
- Elements: `CreateLabel`, `CreateDivider`, `CreateButton(name, cb, variant, icon)`,
  `CreateToggle`, `CreateSlider(name, min, max, default, cb, flag, icon)`,
  `CreateDropdown`, `CreateInput`, `CreateKeybind`.
  Table form works everywhere: `CreateToggle({ Name=..., Default=..., Callback=..., Flag=..., Icon=... })`.
- Variants on buttons: `"Default"`, `"Accent"`, `"Danger"`.
- Stateful creators return a handle: `:Get()`, `:Set(value)`; dropdowns add `:SetItems(items[, keepValue])`.
- Callback errors are swallowed unless `RUI.Debug = true`.

## Flags and configs

Every stateful element gets a flag (auto-named positionally - pass your own `Flag`
to keep configs stable when reordering).

```lua
RUI:SaveConfig("main")  RUI:LoadConfig("main")  RUI:DeleteConfig("main")
RUI:RenameConfig("main", "better")  RUI:GetConfigs()  RUI:ResetAll()
```

Configs are per script under `RUI/<scope>/Configs/<name>.cfg`. Scope resolution:
`CreateWindow{ConfigScope=}`, then `getgenv().RUI_CONFIG_SCOPE`, then script name,
then chunk name. A starred config auto-applies on the next window creation.

## Themes

```lua
RUI:GetThemes()        -- {"Dark","Light","FinWare","Forest","Ruby","Ocean", ...}
RUI:SetTheme("FinWare")
RUI:AddTheme("Mine", { Accent = Color3.fromRGB(0,255,170) })  -- partial merge, Color3 only
```

Theme keys: Background, Container, Section, Border, Accent, Text, SubText, Hover,
Click, Notification, Shadow. Default theme is `FinWare`.

## Notifications

```lua
RUI:Notify("Title", "Description", 3)
RUI:Notify{ Title = "T", Content = "C", Duration = 3, Type = "warning", Long = true, Icon = "star" }
-- shorthands: NotifyInfo, NotifySuccess, NotifyWarning, NotifyError, NotifyEvent, NotifyLong
```

Three visible at once, the rest queue.

## Dialogs (from any script that loaded RUI)

```lua
RUI:Alert(title, content[, { Icon, Confirm, ConfirmIcon, Width }])
RUI:Confirm(title, content, onConfirm[, { Icon, Cancel, Danger, ... }])
RUI:Prompt{ Title, Content, Text, Placeholder, OnConfirm = function(value) end }
RUI:Modal{ Title, Content, Field = { Text, Placeholder, MaxLength }, Confirm, Cancel,
           Danger, Pages = { {...}, {...} }, OnConfirm = function(value) end }
RUI:Onboarding(title, pages, onFinish)
```

Icon slots accept: a name from `RUI:GetIcons()`, a raw `rbxassetid://`, an http URL,
or a sheet table `{ Image, Offset, Size }`.

## Window methods

```lua
Win:SetTitle("New")  Win:Toggle()  Win:Lock()  Win:Unlock()
Win:SelectTab("Name")  Win:SetKeybind(Enum.KeyCode.RightShift)
Win:SetScriptInfo(text)  Win:CollectConfig()  Win:ApplyConfig(data)
```

Fields: `Win.Tabs`, `Win.CurrentTab`, `Win.Hidden`, `Win.Minimized`, `Win.Maximized`,
`Win.Locked`, `Win.Keybind`, `Win.UserOpacity`. Global: `RUI:GetWindow()`,
`RUI.Windows`, `RUI:Unload()`.

## Teleport queue

The shipped RUI build keeps FinWare auto-exec alive across server hops and teleports. The Settings toggle writes `RUI/queue.cfg`; the generated boot lives at `RUI/teleport-boot.lua`.

```lua
RUI:QueueOnTeleport(code)          -- queue arbitrary Luau for the next teleport
RUI:ArmTeleportQueue(placeId?)     -- force-arm the FinWare boot queue
local s = RUI:GetTeleportQueueState()
-- s.On, s.Armed, s.LastReason, s.LastOk, s.LastMode, s.LastError,
-- s.QueueFunction, s.FinWareSession, s.PlaceAllowed, s.PlaceId, s.BootFile
```

Arming is universal for a loader-launched FinWare session via `FINWARE_LOADER_LAST`, `FINWARE_LOAD_TOKEN`, `FINWARE_AUTHED`, or `FINWARE_TELEPORT_QUEUE`. A built-in place table is only the fallback for a manually executed RUI copy. The boot re-queues itself before loading the Aegis loader, so fast repeated hops survive before RUI reloads in the destination server.

## Key gate (optional)

Register a service BEFORE CreateWindow, then pass `KeySystem` to it:

```lua
RUI.Services.demo = {
    Name = "Demo",
    New = function()
        return {
            Verify = function(key)
                if key == "letmein" then
                    getgenv().SCRIPT_KEY = key
                    return true, "Key valid"
                end
                return false, "Wrong key"
            end,
            Copy = function() return "https://example.com/key" end,
        }
    end,
}
-- CreateWindow{ ..., KeySystem = { Title = "...", API = { { Title = "Demo", Type = "demo" } } } }
while not RUI:HasKey() do task.wait(0.1) end
```

## Gotchas

- Tabs are lazy; elements exist only after first open.
- Callback errors are silent unless `RUI.Debug = true`.
- Custom tabs must set `tabObj.ContentRoot` to a CanvasGroup or they never show.
- Unknown icon names render nothing; `RUI:GetIcons()` lists valid ones.
- RightShift toggles the window, Escape hides it (both respect Lock).
- The FAB is shown on touch devices by default and can be toggled anywhere via
  the Dynamic Island or Settings.
- The key gate owns the screen for its window; never stack two gates.
- Dynamic Island, sidebar collapse and search palette are window features; the
  search palette blocks other input while open.
