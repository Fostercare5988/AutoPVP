-- AutoPVP enemy frame: the other team as rows, in battlegrounds and arenas. A
-- battleground's are in class order; an arena has one slot for each enemy found or not (a
-- "?" until he is), in the order they were found, so a row never moves under a click, and
-- shows more of each. One function redraws a row from its entry (Track.lua).
local _, A = ...
local db = A.db
local T, Bars = A.Track, A.Bars
local V = {}
A.Rows = V

local POWER = { [0] = { 0.25, 0.45, 1 }, [1] = { 1, 0.2, 0.2 }, [3] = { 1, 0.9, 0.2 } }
local GOLD, BLUE = { 1, 0.82, 0 }, { 0.25, 0.6, 1 }
local TRINKET_ICON = { Horde = "Interface\\Icons\\INV_Jewelry_TrinketPVP_02", Alliance = "Interface\\Icons\\INV_Jewelry_TrinketPVP_01" }
-- By UnitRace's second answer and the scoreboard's race (KP-39).
local HORDE = { Orc = true, Undead = true, Scourge = true, Tauren = true, Troll = true }
local RACE = { Human = 20600, Dwarf = 20594, ["Night Elf"] = 20580, NightElf = 20580, Gnome = 20589, Orc = 20572,
    Undead = 7744, Scourge = 7744, Tauren = 20549, Troll = 20554 }
-- Each racial has a switch (A.here.racials[key], false hides it).
V.RACIALS = { { "Human", "Perception", 20600 }, { "Dwarf", "Stoneform", 20594 }, { "NightElf", "Shadowmeld", 20580 },
    { "Gnome", "Escape Artist", 20589 }, { "Orc", "Blood Fury", 20572 }, { "Undead", "Will of the Forsaken", 7744 },
    { "Tauren", "War Stomp", 20549 }, { "Troll", "Berserking", 20554 } }
local RACIAL_KEY = { [26296] = "Troll", [26297] = "Troll" }
for _, r in ipairs(V.RACIALS) do RACIAL_KEY[r[3]] = r[1] end
local ICON = {}
local function SpellIcon(id)
    if not ICON[id] then ICON[id] = select(3, GetSpellInfo(id)) or "Interface\\Icons\\INV_Misc_QuestionMark" end
    return ICON[id]
end
-- Built once: a redraw on every health change makes no strings or tables.
local PCT, NUM, UNSEEN, LAST, HEALS = A.PCT, {}, {}, {}, {}
for i = 0, 100 do NUM[i] = tostring(i) end
local function Percent(e) return e.hp and math.floor(e.hp * 100 + 0.5) end

-- A cooldown's number fits inside its icon (the player, 2026-11-23): "3m" above a
-- minute, "45" below, in a font sized to the icon.
local Up, Down = Enum.NumericRuleFormatRounding.Up, Enum.NumericRuleFormatRounding.Down
local function Short(rounding, seconds)
    local f = C_StringUtil.CreateNumericRuleFormatter()
    f:SetBreakpoints({
        { threshold = 0, step = 1, rounding = rounding, format = seconds },
        { threshold = 60, step = 1, rounding = rounding, format = "%dm", components = { { div = 60, step = 1, rounding = rounding } } },
    })
    return f
end
local LEFT = Short(Up, "%d")
-- An enemy out of view: how long since he was last seen ("STEALTH 12s", "40%  7s").
local SINCE = { { property = Enum.DurationTextBindingProperty.ElapsedDuration, formatter = Short(Down, "%ds") } }
local HIDDEN = {}
for key, text in pairs(T.LABEL) do HIDDEN[key] = text .. " {}" end
local REMAINING = Enum.DurationTextBindingProperty.RemainingDuration
local DEAD = { [true] = { { property = REMAINING, formatter = Bars.GUESS } },
    [false] = { { property = REMAINING, formatter = Bars.PLAIN } } }

local main = CreateFrame("Frame", "AutoPVP_Enemies", UIParent)
main:SetHeight(18)
A.Movable(main, "TOPRIGHT", -260, -200, nil, true) -- a click in a fight never drags it
main.title = A.Text(main, 13)
main.title:SetPoint("TOPLEFT", main, "TOPLEFT", 0, 0)
main.rows = {}
main:Hide()

-- Building a row ------------------------------------------------------------------
local function Icon(parent)
    local f = CreateFrame("Frame", nil, parent)
    f.tex = f:CreateTexture(nil, "ARTWORK")
    f.tex:SetAllPoints(f)
    f.tex:SetMask(A.MASK)
    f.cd = CreateFrame("Cooldown", nil, f)
    f.cd:SetAllPoints(f)
    f.cd:SetSwipeTexture(A.MASK)
    f.cd:SetCountdownFormatter(LEFT)
    return f
end
local function IconSize(f, h)
    f:SetWidth(h)
    f:SetHeight(h)
    f.cd:GetCountdownFontString():SetFont("Fonts\\ARIALN.TTF", math.max(9, math.floor(h * 0.55)), "OUTLINE")
end
-- The arena's extra parts sit on one frame, hidden elsewhere: whom he targets, what
-- holds him (crowd control) at the left edge and his big defensive after his health
-- (the player's pick, 2026-12-07), each with its time, his power, the diminishing returns
-- right of the raid mark's place, and his cooldowns in the cast bar's lane, as many as
-- fit (the player's choice, 2026-11-30: "Cast-bar lane"); the cast covers them while it runs.
local function PlaceLane(r, i)
    local b, h = r.lane[i], A.here.height
    IconSize(b, h)
    b:ClearAllPoints()
    b:SetPoint("RIGHT", r.racial, "LEFT", -3 - (i - 1) * (h + 2), 0)
end
local function PlaceDR(r, i)
    local d, h = r.drs[i], A.here.height
    local s = math.floor(h * 0.75)
    d:SetWidth(s)
    d:SetHeight(s)
    d.text:SetFont("Fonts\\ARIALN.TTF", math.max(9, math.floor(s * 0.5)), "OUTLINE")
    d:ClearAllPoints()
    d:SetPoint("LEFT", r, "RIGHT", 6 + h + (i - 1) * (s + 2), 0)
end
local function Duel(r)
    local d = CreateFrame("Frame", nil, r.health)
    d:SetAllPoints(r)
    r.duel, r.drs, r.lane = d, {}, {}
    r.aim = A.Text(d, 12)
    r.aim:SetPoint("RIGHT", r.count, "LEFT", -6, 0)
    r.hold = Icon(d)
    r.hold:SetPoint("LEFT", r, "LEFT", 2, 0)
    r.hold:Hide()
    r.guard = Icon(d)
    r.guard:SetPoint("LEFT", r.status, "RIGHT", 6, 0)
    r.guard:Hide()
    r.power = CreateFrame("StatusBar", nil, d)
    r.power:SetStatusBarTexture(A.GLOSS)
    r.power:SetMinMaxValues(0, 1)
    r.power:SetPoint("TOPLEFT", r, "BOTTOMLEFT", 0, -1)
    r.power:SetPoint("TOPRIGHT", r, "BOTTOMRIGHT", 0, -1)
    r.power:SetHeight(6)
    r.power:Hide()
end
local function Layout(r, i)
    local s, arena = A.here, A.place == "arena"
    local h = s.height
    r:SetWidth(s.width)
    r:SetHeight(h)
    r:ClearAllPoints()
    r:SetPoint("TOPLEFT", main, "TOPLEFT", 0, -18 - (i - 1) * (h + V.Gap()))
    for _, fs in ipairs({ r.name, r.status, r.count }) do fs:SetFont("Fonts\\ARIALN.TTF", s.text, "OUTLINE") end
    r.yards:SetFont("Fonts\\ARIALN.TTF", arena and s.text or s.text + 2, arena and "OUTLINE" or "THICKOUTLINE")
    r.cast.text:SetFont("Fonts\\ARIALN.TTF", math.max(8, s.text - 3), "OUTLINE")
    r.mark:SetWidth(h)
    r.mark:SetHeight(h)
    IconSize(r.trinket, h)
    IconSize(r.racial, h)
    -- The racial takes the trinket's place when the trinket is switched off.
    r.racial:ClearAllPoints()
    if s.trinket then r.racial:SetPoint("RIGHT", r.trinket, "LEFT", -2, 0) else r.racial:SetPoint("RIGHT", r, "LEFT", -3, 0) end
    r.stealthIcon:SetWidth(h - 4)
    r.stealthIcon:SetHeight(h - 4)
    r.lead = nil -- the name is placed again at the next draw
    r.cast:SetWidth(s.width * 0.75)
    r.cast:SetHeight(h)
    r.cast.icon:SetWidth(h)
    r.cast.icon:SetHeight(h)
    if arena and not r.duel then Duel(r) end
    if r.duel then r.duel:SetShown(arena) end
    if not arena then return end
    r.aim:SetFont("Fonts\\ARIALN.TTF", math.max(8, s.text - 2), "OUTLINE")
    IconSize(r.hold, h - 4)
    IconSize(r.guard, h - 4)
    for j = 1, #r.drs do PlaceDR(r, j) end
    for j = 1, #r.lane do PlaceLane(r, j) end
end
-- Between two rows: an arena has the power bar there.
function V.Gap() return A.place == "arena" and A.here.power and 9 or 3 end

-- Shift-click: his name and class to your team (a sample's only to you). Ctrl-click on
-- one opening a flag: that.
local function Say(e)
    if IsShiftKeyDown() then
        local class = e.class and (string.sub(e.class, 1, 1) .. string.lower(string.sub(e.class, 2)))
        local text = A.StripRealm(e.name) .. (class and " (" .. class .. ")" or "")
        if e.sample then A.Print(text) else A.Announce(text) end
    elseif IsControlKeyDown() then
        A.FlagWatch.Announce(e)
    else
        return false
    end
    return true
end
local function Row(i)
    local r = CreateFrame("Button", nil, main)
    A.UnitButton(r)
    A.DragBy(r, main)
    r:SetScript("OnClick", function()
        local e = r.entry
        if e and not Say(e) and not e.guid then A.Select(e.name, nil, GetMouseButtonClicked()) end
    end)
    r:SetScript("OnEnter", function()
        local e = r.entry
        if e and e.opening then
            GameTooltip:SetOwner(r, "ANCHOR_RIGHT")
            GameTooltip:SetText("Opening " .. e.opening, 1, 0.25, 0.25)
            GameTooltip:AddLine("Ctrl-click: announce in chat", 0.75, 0.75, 0.75)
            GameTooltip:Show()
        end
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r.edge = r:CreateTexture(nil, "BACKGROUND")
    r.edge:SetPoint("TOPLEFT", r, "TOPLEFT", -2, 2)
    r.edge:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", 2, -2)
    A.Surface(r, 0.75)
    r.health = CreateFrame("StatusBar", nil, r)
    r.health:SetStatusBarTexture(A.GLOSS)
    r.health:SetAllPoints(r)
    r.health:SetMinMaxValues(0, 1)
    -- A battleground's enemy within 80 yards.
    r.stripe = r.health:CreateTexture(nil, "OVERLAY")
    r.stripe:SetTexture(0.35, 1, 0.45)
    r.stripe:SetWidth(3)
    r.stripe:SetPoint("TOPLEFT", r, "TOPLEFT", 0, 0)
    r.stripe:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 0, 0)
    -- A hidden enemy: the spell's own icon at the left edge, the name after it.
    r.stealthIcon = r.health:CreateTexture(nil, "OVERLAY")
    r.stealthIcon:SetPoint("LEFT", r, "LEFT", 2, 0)
    r.stealthIcon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    r.stealthIcon:Hide()
    -- Left: the name, then the health (or DEAD, STEALTH...). Right edge: the
    -- group's target count, then the yards (player's layout, 2026-11-23).
    r.name = A.Text(r.health, 12)
    r.status = A.Text(r.health, 12)
    r.status:SetPoint("LEFT", r.name, "RIGHT", 6, 0)
    r.yards = A.Text(r.health, 12)
    r.yards:SetPoint("RIGHT", r, "RIGHT", -4, 0)
    r.count = A.Text(r.health, 12)
    r.count:SetPoint("RIGHT", r.yards, "LEFT", -6, 0)
    r.count:SetTextColor(1, 0.6, 0.1)
    r.mark = r.health:CreateTexture(nil, "OVERLAY")
    r.mark:SetTexture("Interface\\TargetingFrame\\UI-RaidTargetingIcons")
    r.mark:SetPoint("LEFT", r, "RIGHT", 3, 0)
    r.trinket, r.racial = Icon(r), Icon(r)
    r.trinket:SetPoint("RIGHT", r, "LEFT", -3, 0)
    r.cast = CreateFrame("StatusBar", nil, r)
    r.cast:SetStatusBarTexture(A.GLOSS)
    r.cast:SetPoint("RIGHT", r.racial, "LEFT", -3, 0)
    A.Surface(r.cast, 0.7)
    r.cast.text = A.Text(r.cast, 11)
    r.cast.text:SetPoint("LEFT", r.cast, "LEFT", 3, 0)
    r.cast.icon = r.cast:CreateTexture(nil, "ARTWORK")
    r.cast.icon:SetPoint("RIGHT", r.cast, "LEFT", -1, 0)
    -- The cast bar and its icon target the caster too (a heal, an Opening at a flag).
    r.castButton = CreateFrame("Button", nil, r.cast)
    r.castButton:SetPoint("TOPLEFT", r.cast.icon, "TOPLEFT", 0, 0)
    r.castButton:SetPoint("BOTTOMRIGHT", r.cast, "BOTTOMRIGHT", 0, 0)
    A.UnitButton(r.castButton)
    r.castButton:SetScript("OnClick", function() if r.entry then Say(r.entry) end end)
    r.cast.span = C_DurationUtil.CreateDuration()
    r.cast:Hide()
    r.span = C_DurationUtil.CreateDuration()
    r.clock = C_DurationUtil.CreateDurationTextBinding()
    r.clock:SetFontString(r.status)
    r.clock:SetDuration(r.span)
    main.rows[i] = r
    Layout(r, i)
    return r
end

-- Drawing a row --------------------------------------------------------------------
local function RowOf(e)
    local r = e.row
    return r and r.entry == e and r or nil
end
-- Gold around your target, blue around your focus.
local function Edge(r, e)
    local edge = e.guid and (e.guid == T.target and GOLD or e.guid == T.focus and BLUE)
    if edge then r.edge:SetTexture(edge[1], edge[2], edge[3]); r.edge:Show() else r.edge:Hide() end
end
function V.Edge(e)
    local r = RowOf(e)
    if r then Edge(r, e) end
end
local function Power(r, e)
    local c = POWER[e.sample and 0 or UnitPowerType(e.guid)] or POWER[0]
    local max = e.sample and 1 or UnitPowerMax(e.guid)
    r.power:SetStatusBarColor(c[1], c[2], c[3])
    r.power:SetValue(e.sample and 0.6 or max and max > 0 and UnitPower(e.guid) / max or 0)
end
function V.Power(e)
    local r = RowOf(e)
    if r then Power(r, e) end
end
-- In view his distance; else how far you are from a hidden one's last spot ("~18 yd",
-- lilac: a place, not him).
local function Yards(e)
    if not A.here.yards or e.dead then return "" end
    if e.visible then return A.YardText(e.yards, e.blocked) end
    local n = e.lastYards
    if n and not LAST[n] then LAST[n] = "|cffb59cff~" .. n .. " yd|r" end
    return n and LAST[n] or ""
end
function V.Yards(e)
    local r = RowOf(e)
    if r then r.yards:SetText(Yards(e)) end
end
-- After the name: his health, or why there is none. Health nobody has read is not made up.
local function Clock(r, from, to, format, parts)
    r.span:SetTimeSpan(from, to)
    r.clock:SetTextFormat(format, parts)
    r.clock:SetEnabled(true)
end
local function Status(r, e, hidden)
    local pct = Percent(e)
    local wave, guessed
    if e.dead and not e.sample then wave, guessed = A.NextWave() end
    r.pct = nil
    if wave then return Clock(r, GetTime(), wave, "DEAD {}", DEAD[guessed and true or false]) end
    if e.hiddenAt and not e.visible and not e.dead and (hidden or pct) then
        if pct and not UNSEEN[pct] then UNSEEN[pct] = PCT[pct] .. "  |cff9a9a9a{}|r" end
        return Clock(r, e.hiddenAt, e.hiddenAt + 3600, hidden and HIDDEN[e.stealth] or UNSEEN[pct], SINCE)
    end
    r.clock:SetEnabled(false)
    if not (e.dead or e.feign or e.opening or hidden) then r.pct = PCT[pct] end
    r.status:SetText(e.dead and "DEAD" or e.feign and "|cffffd100FEIGN|r" or e.opening and "|cffff4040OPENING|r"
        or hidden and T.LABEL[e.stealth] or r.pct or "")
end
-- A health change alone (Track.lua): the bar, and the percent where the row shows it;
-- out of view the percent goes with its clock, so the whole row.
function V.Health(e)
    local r = RowOf(e)
    if not r then return end
    if e.hiddenAt and not e.visible then return V.Row(e) end
    r.health:SetValue(e.dead and 0 or e.hp or 1)
    local pct = PCT[Percent(e)]
    if r.pct and r.pct ~= pct then r.pct = pct; r.status:SetText(pct) end
end

-- "> YOU" in red; a teammate's name in his class colour.
local function Aim(e)
    if e.sample or e.dead then return not e.dead and e.aim or "" end
    if e.aim == UnitGUID("player") then return "|cffff3030> YOU|r" end
    return e.aim and A.Ours(e.aim) and "> " .. A.Colored(UnitName(e.aim) or "?", select(2, UnitClass(e.aim))) or ""
end
local groups = {}
local function DrawDuel(r, e, hold)
    if hold and (r.holdOf ~= hold or r.holdTo ~= hold.to) then
        r.hold.tex:SetTexture(hold.icon or SpellIcon(hold.spell))
        if hold.to then r.hold.cd:SetCooldown(hold.from, hold.to - hold.from) else r.hold.cd:Clear() end
    end
    r.holdOf, r.holdTo = hold, hold and hold.to
    r.hold:SetShown(hold and true or false)
    local guard = A.here.defensives and not e.dead and e.guard or nil
    if guard and (r.guardOf ~= guard or r.guardTo ~= guard.to) then
        r.guard.tex:SetTexture(guard.icon or SpellIcon(guard.spell))
        if guard.to then r.guard.cd:SetCooldown(guard.from, guard.to - guard.from) else r.guard.cd:Clear() end
    end
    r.guardOf, r.guardTo = guard, guard and guard.to
    r.guard:SetShown(guard and true or false)
    r.aim:SetText(Aim(e))
    -- The next hold's length on each (½, ¼, IMM), once play has proven the server's rule.
    A.Spells.Groups(e, groups)
    if e.dead then for i = #groups, 1, -1 do groups[i] = nil end end
    for i = 1, math.max(math.min(#groups, 3), #r.drs) do
        local st, d = groups[i], r.drs[i]
        if st and not d then
            d = CreateFrame("Frame", nil, r.duel)
            d.tex = d:CreateTexture(nil, "ARTWORK")
            d.tex:SetAllPoints(d)
            d.tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
            d.text = A.Text(d, 10)
            d.text:SetPoint("BOTTOM", d, "BOTTOM", 0, 1)
            r.drs[i] = d
            PlaceDR(r, i)
        end
        if st then
            d.tex:SetTexture(st.icon or SpellIcon(st.spell))
            d.text:SetText(A.Spells.Label(st))
        end
        d:SetShown(st and true or false)
    end
    -- His cooldowns, newest by the trinket, while no cast covers the lane.
    local n = 0
    if A.here.cooldowns and e.cds and not e.dead and not r.cast:IsShown() then
        n = math.min(#e.cds, math.max(1, math.floor(A.here.width * 0.75 / (A.here.height + 2))))
    end
    for i = 1, math.max(n, #r.lane) do
        local b = r.lane[i]
        if i <= n then
            local c = e.cds[i]
            if not b then b = Icon(r.duel); r.lane[i] = b; PlaceLane(r, i) end
            if b.spell ~= c.spell or b.at ~= c.at then
                b.spell, b.at = c.spell, c.at
                b.tex:SetTexture(c.icon or SpellIcon(c.spell))
                b.cd:SetCooldown(c.at, c.secs)
            end
        elseif b.at then
            b.spell, b.at = nil, nil
            b.cd:Clear()
        end
        b:SetShown(i <= n)
    end
    r.power:SetShown(A.here.power and (e.guid or e.sample) and true or false)
    if r.power:IsShown() then Power(r, e) end
end

-- What a sweep shows is written when a use starts or the row shows another enemy.
local function Used(r, icon, key, at, seconds)
    if r[key] == at then return end
    r[key] = at
    if at then icon.cd:SetCooldown(at, seconds) else icon.cd:Clear() end
end
function V.Row(e)
    local r = RowOf(e)
    if not r then return end
    local s = A.here
    local cc = e.class and RAID_CLASS_COLORS[e.class]
    local hidden = e.stealth and not e.dead
    r.health:SetStatusBarColor(cc and cc.r or 0.5, cc and cc.g or 0.5, cc and cc.b or 0.5)
    r.health:SetValue(e.dead and 0 or e.hp or 1)
    -- What holds him takes the left edge; else a hidden enemy's stealth spell.
    -- Not dimmed: the icon and the label say it (the player, 2026-11-23).
    local hold = A.place == "arena" and not e.dead and e.hold or nil
    local icon = not hold and hidden and e.stealthSpell and SpellIcon(e.stealthSpell) or nil
    if r.stealthTex ~= icon then
        r.stealthTex = icon
        r.stealthIcon:SetTexture(icon)
        r.stealthIcon:SetShown(icon and true or false)
    end
    local lead = (icon or hold) and s.height or 6
    if r.lead ~= lead then
        r.lead = lead
        r.name:ClearAllPoints()
        r.name:SetPoint("LEFT", r, "LEFT", lead, 0)
    end
    e.short = e.short or A.StripRealm(e.name)
    local name = s.realm and e.name or e.short
    -- A healer's name after a green + (Track.lua).
    if e.healer and s.healers then
        HEALS[name] = HEALS[name] or "|cff59ff72+|r" .. name
        name = HEALS[name]
    end
    r.name:SetText(name)
    Status(r, e, hidden)
    r.count:SetText(s.targets and e.count and e.count > 0 and NUM[e.count] or "")
    r.yards:SetText(Yards(e))
    r.stripe:SetShown(s.range and e.inRange and true or false)
    if e.mark then SetRaidTargetIconTexture(r.mark, e.mark); r.mark:Show() else r.mark:Hide() end
    Edge(r, e)
    -- The trinket of his side, which his race tells (teams of both factions
    -- meet in battlegrounds, servers/octowow.md); the other faction until known.
    local side = e.race and (HORDE[e.race] and "Horde" or "Alliance") or A.OTHER[UnitFactionGroup("player")]
    if r.side ~= side then r.side = side; r.trinket.tex:SetTexture(TRINKET_ICON[side]) end
    r.trinket:SetShown(s.trinket or false)
    Used(r, r.trinket, "trinketAt", e.trinketAt, 180)
    local racial = e.racial or (e.race and RACE[e.race])
    if racial and s.racials[RACIAL_KEY[racial]] == false then racial = nil end
    r.racial:SetShown(racial and true or false)
    if racial and r.racialSpell ~= racial then r.racialSpell = racial; r.racial.tex:SetTexture(SpellIcon(racial)) end
    -- A racial switched off has no sweep either.
    Used(r, r.racial, "racialAt", racial and e.racialAt or nil, racial and T.RACIAL[racial])
    if s.casts and e.castTo and e.castTo > GetTime() and e.visible and not e.dead then
        r.cast.span:SetTimeSpan(e.castFrom, e.castTo)
        r.cast:SetTimerDuration(r.cast.span, Enum.StatusBarInterpolation.Immediate,
            e.channel and Enum.StatusBarTimerDirection.RemainingTime or Enum.StatusBarTimerDirection.ElapsedTime)
        if e.castLocked then r.cast:SetStatusBarColor(0.55, 0.55, 0.55)
        elseif e.channel then r.cast:SetStatusBarColor(0.3, 0.55, 1)
        else r.cast:SetStatusBarColor(1, 0.55, 0.1) end
        r.cast.text:SetText(e.castName)
        r.cast.icon:SetTexture(e.castIcon)
        r.cast:Show()
    else
        r.cast:Hide()
    end
    -- Bound again only when the row shows another unit, not on every redraw.
    if r.bound ~= e.guid then
        r.bound = e.guid
        A.Bind(r, e.guid)
        A.Bind(r.castButton, e.guid)
    end
    if A.place == "arena" then DrawDuel(r, e, hold) end
end
-- An arena enemy nobody has found yet: the frame shows the whole team from the start,
-- and the slot fills where it stands.
local BLANK = { name = "|cff8c8c8c?|r" }
local function Blank(r)
    r.entry, BLANK.row = BLANK, r
    V.Row(BLANK)
    r.entry, BLANK.row = nil, nil
    r.health:SetValue(0)
    r.trinket:Hide()
end

-- The frame ------------------------------------------------------------------------
-- The preview: made-up enemies of the size of the place. The real ones go on unseen.
local SAMPLES = { { "Brightblade", "WARRIOR", nil, "Human" }, { "Morwenna", "PRIEST", nil, "Undead" },
    { "Thandril-NZ", "ROGUE", "STEALTH", "NightElf" }, { "Ashka", "MAGE", nil, "Gnome" }, { "Durnhal", "PALADIN", nil, "Dwarf" },
    { "Velyra", "DRUID", nil, "NightElf" }, { "Korvash", "HUNTER", nil, "Orc" }, { "Syl", "WARLOCK", nil, "Undead" },
    { "Grimtusk", "SHAMAN", nil, "Tauren" }, { "Elowen", "PRIEST", nil, "Human" } }
local TEAM = { wsg = 10, ab = 15, av = 40, arena = 3, world = 0 }
local samples, sampled = {}, nil
local function Sample()
    sampled = A.previewing
    for i = #samples, 1, -1 do samples[i] = nil end
    for i = 1, sampled and TEAM[sampled] or 0 do
        local s = SAMPLES[(i - 1) % #SAMPLES + 1]
        samples[i] = { sample = true, name = i > #SAMPLES and s[1] .. i or s[1], class = s[2], stealth = s[3], race = s[4],
            stealthSpell = s[3] and 1787, hp = 1 - (i % 4) * 0.2, dead = i == 4 or nil, count = i == 2 and 3 or nil,
            healer = s[2] == "PRIEST" or nil,
            visible = true, yards = 14 + i * 13, inRange = sampled ~= "arena" and i < 6 or nil }
    end
    if sampled ~= "arena" then return end
    -- The whole row: a Polymorph and its ½ on the first, Shield Wall (871,
    -- octowow.st/db) after his health, a Kick and a Blink in his lane; the second
    -- targets you.
    local now, e, poly = GetTime(), samples[1], "Interface\\Icons\\Spell_Nature_Polymorph"
    e.hold = { icon = poly, from = now, to = now + 8, rank = 5 }
    e.guard = { spell = 871, from = now, to = now + 10, rank = 2 }
    e.recent = { incap = { { icon = poly, level = 1, from = now } } }
    e.cds = { { icon = "Interface\\Icons\\Ability_Kick", at = now, secs = 10 },
        { icon = "Interface\\Icons\\Spell_Arcane_Blink", at = now - 5, secs = 15 } }
    samples[2].aim = "|cffff3030> YOU|r"
end

local function Shown() return A.previewing and samples or T.list end
-- In an arena the other team is as large as yours, found or not, until the
-- scoreboard names it.
local function Total()
    if A.place == "world" then return 0 end
    return math.max(#Shown(), A.place == "arena" and not A.previewing and A.Arena.Size() or 0)
end
-- "Enemies 4/5", how many are near, and how many target you; written when a number
-- changes, and only on the frame on screen.
local titled
function V.Title()
    if not main:IsShown() then return end
    local dead, near, onMe, me, total, range = 0, 0, 0, UnitGUID("player"), Total(), A.here.range
    for _, e in ipairs(Shown()) do
        if e.dead then dead = dead + 1 elseif e.aim and (e.sample or e.aim == me) then onMe = onMe + 1 end
        if range and e.inRange then near = near + 1 end
    end
    local now = ((total * 100 + dead) * 100 + near) * 100 + onMe
    if now == titled then return end
    titled = now
    main.title:SetText("Enemies " .. total - dead .. "/" .. total .. (near > 0 and "   |cff59ff72" .. near .. " in range|r" or "")
        .. (onMe > 0 and "  |cffff3030" .. onMe .. " on you|r" or ""))
end

local function ByClass(a, b)
    if (a.class or "") ~= (b.class or "") then return (a.class or "") < (b.class or "") end
    return a.name < b.name
end
local dirty
-- With the place's switch off no row is drawn: each row lets go of its enemy, so
-- what changes on him draws nothing (40 rows in Alterac Valley took 8 to 12 ms a
-- redraw, /lag 2026-12-06, with the frame off).
local function Draw()
    if dirty then dirty:Cancel(); dirty = nil end
    local rows, total = Shown(), A.here.show and Total() or 0
    if total > 0 and A.place ~= "arena" then table.sort(rows, ByClass) end
    for i = 1, math.max(total, #main.rows) do
        local e, r = rows[i], main.rows[i] or Row(i)
        if i > total then
            r.entry = nil
            r.clock:SetEnabled(false)
        elseif e then
            r.entry, e.row = e, r
            V.Row(e)
        else
            Blank(r)
        end
        r:SetShown(i <= total)
    end
    if total > 0 then main:SetHeight(18 + total * (A.here.height + V.Gap())) end
    main:SetShown(total > 0 and A.here.show)
    V.Title()
end
function V.Dirty()
    if not dirty then dirty = C_Timer.NewTimer(0, Draw) end
end
-- Whether the rows show what the distance look finds (Track.lua): yards, or who is near.
function V.Looks()
    local s = A.zone.set
    return s.show and (s.yards or s.range) and true or false
end
-- An enemy came into view or left it.
function V.Seen(e)
    if e.visible then A.FlagWatch.Appeared(e) else A.FlagWatch.Gone(e) end
end
A.OnPlace(function()
    if sampled ~= A.previewing then Sample() end
    if A.place ~= "world" then
        main:SetWidth(A.here.width)
        for i, r in ipairs(main.rows) do Layout(r, i) end
    end
    Draw()
end)

-- Key bindings (Bindings.xml, Key Bindings > AutoPVP): target or focus enemy N,
-- as a left or right click on his row does; a row still a "?" does nothing.
BINDING_HEADER_AUTOPVP = "AutoPVP"
for i = 1, 5 do
    _G["BINDING_NAME_AUTOPVP_TARGET" .. i] = "Target enemy " .. i
    _G["BINDING_NAME_AUTOPVP_FOCUS" .. i] = "Focus enemy " .. i
end
AutoPVP = { Bind = function(i, focus)
    local r = main.rows[i]
    if r and r.entry and r:IsShown() then r:Click(focus and "RightButton" or "LeftButton") end
end }
