-- AutoPVP pages in ClassicAPI's Settings window (AddOn Options, or /autopvp): what is the
-- same everywhere, then a page for each place (the player, 2026-12-04: "A page per place").
-- Each fits without scrolling: 14 rows at most, no headings.
local _, A = ...
local db = A.db
local category, pages = nil, {}

-- In a match its own page opens, elsewhere the first.
function A.OpenPage()
    local page = A.zone.place ~= "world" and pages[A.zone.place] or category
    if page then Settings.OpenToCategory(page:GetID()) end
end
-- The preview ends when the window closes.
SettingsPanel:HookScript("OnHide", function() A.Preview(nil) end)

local TIP = {
    queue = "Queue for it with Queue now and at login.",
    release = "Not with a Soulstone or Reincarnation ready.",
    leave = "Stops your cast and leaves; off to stay for the scoreboard.",
    rejoin = "The same battleground with its teams, or the arena type picked above. Three tries.",
    show = "The other team: health, casts, cooldowns and distance. A click targets, a right click focuses.",
    sounds = "The sound with a stealth card and other warnings.",
    sapClick = "A left click on the stealth card casts Sap on him; your target stays. Off: the click targets him.",
    spy = "The enemy players around you, newest on top. Rests in raids.",
    preview = "The frames of this place with samples, to drag where you want them here. It ends when this window closes.",
}
local function Teams()
    local c = Settings.CreateControlTextContainer()
    c:Add("xf", "Mixed", "Cross-Faction teams.")
    c:Add("fx", "Own faction", "Factioned teams.")
    c:Add("fa", "Any", "First Available.")
    return c:GetData()
end
local function Types()
    local c = Settings.CreateControlTextContainer()
    for _, t in ipairs(A.ARENA_TYPES) do c:Add(t[1], t[3]) end
    return c:GetData()
end
-- What a row shows, ticked in a menu: names with their realm, yards, each racial.
-- They are settings as well, so Defaults puts them back.
local function Choose(key, set)
    local function Tick(root, name, label, on)
        local variable = "AutoPVP_" .. key .. "_" .. name
        root:CreateCheckbox(label, on, function() Settings.SetValue(variable, not on()) end)
    end
    MenuUtil.CreateContextMenu(SettingsPanel, function(_, root)
        Tick(root, "realm", "Realm names", function() return set.realm end)
        Tick(root, "yards", "Distance in yards", function() return set.yards end)
        root:CreateTitle("Racial cooldowns")
        for _, r in ipairs(A.Rows.RACIALS) do
            Tick(root, r[1], r[2], function() return set.racials[r[1]] ~= false end)
        end
    end)
end

local function Page(place)
    local key, set = place.key, db.places[place.key]
    local page, layout = Settings.RegisterVerticalLayoutSubcategory(category, place.name)
    pages[key] = page
    local function Register(name, label, t, default)
        local s = Settings.RegisterAddOnSetting(page, "AutoPVP_" .. key .. "_" .. name, name, t, type(default), label, default)
        s:SetValueChangedCallback(A.Apply)
        return s
    end
    local function Setting(name, label) return Register(name, label, set, place.defaults[name]) end
    local function Switch(name, label) return Settings.CreateCheckbox(page, Setting(name, label), TIP[name]) end
    local function Slider(name, label, lo, hi, parent, on)
        local options = Settings.CreateSliderOptions(lo, hi, 1)
        options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right)
        local row = Settings.CreateSlider(page, Setting(name, label), options)
        if parent then row:SetParentInitializer(parent, function() return set[on] end) end
    end
    local function Button(name, text, fn, tip)
        layout:AddInitializer(CreateSettingsButtonInitializer(name, text, fn, tip, true))
    end

    if key == "world" then
        local spy = Switch("spy", "Spy list")
        Slider("spyRows", "Rows shown", 3, 20, spy, "spy")
    else
        local pick = key == "arena" and "kind" or "teams"
        if place.defaults[pick] then
            layout:AddInitializer(CreateSettingsCheckboxDropdownInitializer(
                Setting("queue", "Queue for it"), "Queue for it", TIP.queue,
                Setting(pick, key == "arena" and "Type" or "Teams"), key == "arena" and Types or Teams,
                key == "arena" and "Type" or "Teams", key == "arena" and "Skirmish, or a rated match with your arena team."
                    or "Mixed teams, your own faction, or the first that starts. A choice the server does not list gives Any."))
        else
            Switch("queue", "Queue for it")
        end
        if place.defaults.release then Switch("release", "Release when you die") end
        Switch("leave", "Leave when it ends")
        Switch("rejoin", "Queue again after leaving")
        local show = Switch("show", "Enemy frame")
        Register("realm", "Realm names", set, place.defaults.realm)
        Register("yards", "Distance in yards", set, true)
        for _, r in ipairs(A.Rows.RACIALS) do Register(r[1], r[2], set.racials, true) end
        Button("Rows show", "Choose...", function() Choose(key, set) end,
            "Realm names, distance in yards, and each racial's cooldown.")
        Slider("width", "Width", 100, 320, show, "show")
        Slider("height", "Height", 14, 48, show, "show")
        Slider("text", "Text size", 8, 28, show, "show")
    end
    Slider("barWidth", "Timer bar width", 120, 320)
    Slider("barHeight", "Timer bar height", 14, 36)
    Switch("sounds", "Warning sounds")
    -- Rogues only: no other class can Sap (the player, 2026-11-27).
    if select(2, UnitClass("player")) == "ROGUE" then Switch("sapClick", "Sap on click") end
    Button("Preview frames", "Preview", function() A.Preview(A.previewing ~= key and key or nil) end, TIP.preview)
end

SettingsRegistrar:AddRegistrant(function()
    local layout
    category, layout = Settings.RegisterVerticalLayoutCategory("AutoPVP")
    local function Setting(name, label)
        local default = A.DEFAULTS[name]
        return Settings.RegisterAddOnSetting(category, "AutoPVP_" .. name, name, db, type(default), label, default)
    end
    layout:AddInitializer(CreateSettingsCheckboxWithButtonInitializer(Setting("queueOnLogin", "Queue at login"),
        "Queue now", function() A.Queue.QueueAll() end, nil, false,
        "Ticked: once per session at login. Queue now: everything with Queue for it ticked on its page."))
    layout:AddInitializer(CreateSettingsButtonInitializer("Leave queues", "Leave", function() A.Queue.LeaveQueues() end,
        "Leave every queue you are in.", true))
    Settings.CreateCheckbox(category, Setting("popAlert", "Sound and flash when it pops"),
        "The ready-check sound three times and the taskbar flash. The chat line always shows.")
    local minimap = Setting("minimap", "Minimap button")
    minimap:SetValueChangedCallback(function() A.MinimapButton() end)
    Settings.CreateCheckbox(category, minimap, "Click it to queue or leave, right-click it for the settings of where you are.")
    for _, place in ipairs(A.PLACES) do Page(place) end
    Settings.RegisterAddOnCategory(category)
end)

SLASH_AUTOPVP1, SLASH_AUTOPVP2, SLASH_AUTOPVP3 = "/autopvp", "/abg", "/aa"
SlashCmdList.AUTOPVP = function(msg)
    local word, rest = string.match(string.lower(msg or ""), "^(%S*)%s*(.-)$")
    if word == "q" then
        -- A place's short word or the start of its name: "ab", "arathi".
        local only
        for _, map in ipairs(A.Queue.ORDER) do
            if A.BG[map].place == rest or #rest >= 3 and string.find(string.lower(map), rest, 1, true) == 1 then only = map end
        end
        if rest ~= "" and not only then return A.Print("Queue words: wsg, ab, av, arena.") end
        A.Queue.QueueAll(only)
    elseif word == "leave" then
        A.Queue.LeaveQueues()
    elseif word == "efc" then
        A.Carriers.TargetEnemy()
    elseif word == "sap" then
        A.Stealth.Sap()
    else
        A.OpenPage()
    end
end
