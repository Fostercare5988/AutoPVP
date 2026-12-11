-- AutoPVP pages in ClassicAPI's Settings window (AddOn Options, or /autopvp). The first
-- page: what you queue for, and what is the same everywhere. Then a page for each place
-- (the player, 2026-12-04: "A page per place"), with the sizes of its frames on a page
-- under it, all open in the window's list. No page scrolls (the player: "we don't want
-- to scroll around to find things"): the list shows about 552 pixels, a row is 26 and a
-- heading 45, with 9 between them and 10 above and below (ClassicAPI
-- Settings/Blizzard_SettingsList.lua:54, Blizzard_SettingControls.xml:18).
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
    queue = "Queue now and Queue at login queue it.",
    promote = "While you lead the raid, everyone else is made an assistant, one at a time.",
    release = "Not with a Soulstone or Reincarnation ready.",
    leave = "Stops your cast and leaves; off to stay for the scoreboard.",
    rejoin = "The same battleground with its teams, or the arena type on the first page. Three tries.",
    show = "The other team: health, casts, cooldowns and distance. A click targets, a right click focuses.",
    parts = "What each enemy's row shows.",
    racials = "Each race's cooldown, on the rows of that race.",
    carriers = "Both flag carriers: health, Assault stacks and distance. A click targets.",
    timers = "This battleground's countdowns. Ctrl-click one to announce it.",
    estimate = "Who wins and when, and the bases you need.",
    flagWatch = "A card when an enemy opens a flag or waits in stealth at one.",
    pets = "The other team's pets, under the enemy frame.",
    drink = "A line when an enemy in sight drinks.",
    spy = "The enemy players around you, newest on top. Rests in raids.",
    stealth = "A card while you see a hidden enemy, at any distance, and in arenas one who opens on your group. A click targets him.",
    sapClick = "A left click on the stealth card casts Sap on him; your target stays. Off: the click targets him.",
    sounds = "The sound with a card and the other warnings.",
    preview = "This place's frames with samples, to drag where you want them here. It ends when this window closes.",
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

-- What a row can show and a battleground's countdowns, { key, label, tooltip }: a place
-- has those its defaults have.
local PARTS = { { "realm", "Realm names" }, { "yards", "Distance" }, { "casts", "Cast bars" },
    { "trinket", "PvP trinket" }, { "targets", "Target count", "How many of your group target him." },
    { "healers", "Healers", "A green + before one seen healing others of his team." },
    { "range", "In range", "A green edge on an enemy within 80 yards, and their count in the title." },
    { "power", "Power bar" }, { "cooldowns", "Cooldowns", "His big cooldowns, where his cast bar shows." },
    { "defensives", "Defensives", "Ice Block, Divine Shield, Evasion and the like, after his health, with their time left." } }
local OBJECTIVES = { wsg = { "objectives", "Flag return" }, ab = { "objectives", "Bases" },
    av = { "objectives", "Towers and graveyards", "And the mines." } }
local RACIALS = {}
for i, r in ipairs(A.Rows.RACIALS) do RACIALS[i] = { r[1], r[2] } end

-- A dropdown of ticks over switches of `t` (a place's settings or its racials). The
-- window keeps it as one number, a bit for each option, value 1 the first (ClassicAPI
-- Settings/Blizzard_Settings.lua:545); the number is made from the switches whenever it
-- is read, so each stays a plain true or false in the saved table.
local BIT = { 1 }
for i = 2, 16 do BIT[i] = BIT[i - 1] * 2 end
local function Ticks(page, variable, label, t, list, defaults)
    local options, default = Settings.CreateControlTextContainer(), 0
    for i, o in ipairs(list) do
        options:AddCheckbox(i, o[2], o[3])
        if defaults[o[1]] ~= false then default = default + BIT[i] end
    end
    local setting = Settings.RegisterProxySetting(page, variable, "number", label, default,
        function()
            local n = 0
            for i, o in ipairs(list) do if t[o[1]] ~= false then n = n + BIT[i] end end
            return n
        end,
        function(n)
            for i, o in ipairs(list) do t[o[1]] = math.floor(n / BIT[i]) % 2 == 1 end
        end)
    setting:SetValueChangedCallback(A.Apply)
    local data = options:GetData()
    return setting, function() return data end
end
-- Its text: All, None, all but the few left out, or the few ticked.
local function Summary(t, list)
    return function()
        local on, off = {}, {}
        for _, o in ipairs(list) do
            if t[o[1]] ~= false then on[#on + 1] = o[2] else off[#off + 1] = o[2] end
        end
        if #off == 0 then return "All" end
        if #on == 0 then return "None" end
        if #off < #on then return "All but " .. table.concat(off, ", ") end
        return table.concat(on, ", ")
    end
end

local function Page(place)
    local key, set, defaults = place.key, db.places[place.key], place.defaults
    local page, layout = Settings.RegisterVerticalLayoutSubcategory(category, place.name)
    pages[key] = page
    local function Variable(name) return "AutoPVP_" .. key .. "_" .. name end
    local function Setting(on, name, label)
        local s = Settings.RegisterAddOnSetting(on, Variable(name), name, set, type(defaults[name]), label, defaults[name])
        s:SetValueChangedCallback(A.Apply)
        return s
    end
    local function Header(l, text) l:AddInitializer(CreateSettingsListSectionHeaderInitializer(text)) end
    local function Switch(name, label) return Settings.CreateCheckbox(page, Setting(page, name, label), TIP[name]) end
    -- Indented under `parent` and greyed out while its switch is off.
    local function Under(row, parent, on) row:SetParentInitializer(parent, function() return set[on] end) end
    local function Slider(on, name, label, lo, hi)
        local options = Settings.CreateSliderOptions(lo, hi, 1)
        options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right)
        return Settings.CreateSlider(on, Setting(on, name, label), options)
    end
    local function Choose(name, label, t, list, tip)
        local setting, options = Ticks(page, Variable(name), label, t, list, t == set and defaults or {})
        local row = Settings.CreateDropdown(page, setting, options, tip)
        row.getSelectionTextFunc = Summary(t, list)
        return row
    end
    local function Preview(l)
        l:AddInitializer(CreateSettingsButtonInitializer("Preview frames", "Preview",
            function() A.Preview(A.previewing ~= key and key or nil) end, TIP.preview, true))
    end

    if defaults.leave ~= nil then
        Header(layout, "Match")
        if defaults.promote ~= nil then Switch("promote", "Make everyone assistant") end
        if defaults.release ~= nil then Switch("release", "Release when you die") end
        Switch("leave", "Leave when it ends")
        Switch("rejoin", "Queue again after leaving")
    end
    Header(layout, "On screen")
    if key == "world" then
        local spy = Switch("spy", "Spy list")
        Under(Slider(page, "spyRows", "Rows shown", 3, 20), spy, "spy")
    else
        local parts = {}
        for _, o in ipairs(PARTS) do
            if defaults[o[1]] ~= nil then parts[#parts + 1] = o end
        end
        local tick, options = Ticks(page, Variable("parts"), "Rows show", set, parts, defaults)
        local show = CreateSettingsCheckboxDropdownInitializer(Setting(page, "show", "Enemy frame"), "Enemy frame",
            TIP.show, tick, options, "Rows show", TIP.parts)
        show.getSelectionTextFunc = Summary(set, parts)
        layout:AddInitializer(show)
        Under(Choose("racials", "Racial cooldowns", set.racials, RACIALS, TIP.racials), show, "show")
    end
    if defaults.carriers ~= nil then Switch("carriers", "Flag carriers") end
    if defaults.start ~= nil then
        Choose("timers", "Timers", set, { { "start", "Game start" }, { "healer", "Spirit healer" }, OBJECTIVES[key] }, TIP.timers)
    end
    if defaults.estimate ~= nil then Switch("estimate", "Win estimate") end
    if defaults.flagWatch ~= nil then Switch("flagWatch", "Flag warnings") end
    if defaults.pets ~= nil then Switch("pets", "Enemy pets") end
    if defaults.drink ~= nil then Switch("drink", "Drinking alert") end
    local stealth = Switch("stealth", "Stealth card")
    -- Rogues only: no other class can Sap (the player, 2026-11-27).
    if select(2, UnitClass("player")) == "ROGUE" then Under(Switch("sapClick", "Sap on click"), stealth, "stealth") end
    Switch("sounds", "Warning sounds")

    local sizes, l = page, layout
    if defaults.width then
        Preview(layout)
        sizes, l = Settings.RegisterVerticalLayoutSubcategory(page, "Sizes")
        page:SetExpanded(true)
        Header(l, "Enemy frame")
        for _, s in ipairs({ { "width", "Width", 100, 320 }, { "height", "Height", 14, 48 }, { "text", "Text size", 8, 28 } }) do
            Slider(sizes, s[1], s[2], s[3], s[4]):AddModifyPredicate(function() return set.show end)
        end
    end
    Header(l, "Timer bars")
    Slider(sizes, "barWidth", "Width", 120, 320)
    Slider(sizes, "barHeight", "Height", 14, 36)
    Preview(l)
end

SettingsRegistrar:AddRegistrant(function()
    local layout
    category, layout = Settings.RegisterVerticalLayoutCategory("AutoPVP")
    local function Setting(name, label)
        local default = A.DEFAULTS[name]
        return Settings.RegisterAddOnSetting(category, "AutoPVP_" .. name, name, db, type(default), label, default)
    end
    layout:AddInitializer(CreateSettingsListSectionHeaderInitializer("Queues"))
    layout:AddInitializer(CreateSettingsCheckboxWithButtonInitializer(Setting("queueOnLogin", "Queue at login"),
        "Queue now", function() A.Queue.QueueAll() end, nil, false,
        "Ticked: once per session at login. Queue now: each place ticked below."))
    -- What you queue for, each place's own setting, here beside Queue now.
    for _, place in ipairs(A.PLACES) do
        local key, set, defaults = place.key, db.places[place.key], place.defaults
        local function Own(name, label)
            return Settings.RegisterAddOnSetting(category, "AutoPVP_" .. key .. "_" .. name, name, set, type(defaults[name]), label, defaults[name])
        end
        local arena = key == "arena"
        local pick = arena and "kind" or "teams"
        if defaults[pick] then
            layout:AddInitializer(CreateSettingsCheckboxDropdownInitializer(Own("queue", place.name), place.name, TIP.queue,
                Own(pick, arena and "Type" or "Teams"), arena and Types or Teams, arena and "Type" or "Teams",
                arena and "Skirmish, or a rated match with your arena team."
                    or "Mixed teams, your own faction, or the first that starts. A choice the server does not list gives Any."))
        elseif defaults.queue ~= nil then
            Settings.CreateCheckbox(category, Own("queue", place.name), TIP.queue)
        end
    end
    layout:AddInitializer(CreateSettingsButtonInitializer("Leave queues", "Leave", function() A.Queue.LeaveQueues() end,
        "Leave every queue you are in.", true))
    Settings.CreateCheckbox(category, Setting("popAlert", "Sound and flash when it pops"),
        "The ready-check sound three times and the taskbar flash. The chat line always shows.")
    layout:AddInitializer(CreateSettingsListSectionHeaderInitializer("Minimap"))
    local minimap = Setting("minimap", "Minimap button")
    minimap:SetValueChangedCallback(function() A.MinimapButton() end)
    Settings.CreateCheckbox(category, minimap, "Click it to queue or leave, right-click it for the settings of where you are.")
    for _, place in ipairs(A.PLACES) do Page(place) end
    category:SetExpanded(true)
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
    elseif word == "efc" or word == "fc" then
        A.Carriers.Target(word == "fc")
    elseif word == "sap" then
        A.Stealth.Sap()
    else
        A.OpenPage()
    end
end
