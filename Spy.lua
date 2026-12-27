-- AutoPVP Spy: the enemy players around you in the open world, newest on top. It rests in
-- battlegrounds, arenas and raids. Sightings: tokens (plates, target, mouseover, focus)
-- and, for the far ones, NamPower's SPELL_GO_OTHER and BUFF_ADDED_OTHER (EVENTS.md); then
-- Track.lua follows them.
local _, A = ...
local T = A.Track
local S = {}
A.Spy = S
local list, byGUID = T.list, T.byGUID
local KEEP, DIM, FORGET = 20, 5, 30
local world = A.db.places.world
local active = false

local f = CreateFrame("Frame", "AutoPVP_Spy", UIParent)
f:SetWidth(200)
A.Movable(f, "RIGHT", -40, 120)
A.Surface(f, 0.5)
f.title = A.Text(f, 13)
f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 6, -4)
local close = CreateFrame("Button", nil, f)
close:SetWidth(16)
close:SetHeight(16)
close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -2)
close.text = A.Text(close, 14)
close.text:SetPoint("CENTER", close, "CENTER", 0, 0)
close.text:SetText("x")
f:Hide()
local rows, hovered, waits, Draw = {}, false, false, nil

local function Tooltip(row)
    local e = row.entry
    if not e then return end
    GameTooltip:SetOwner(row, "ANCHOR_LEFT")
    GameTooltip:SetText(e.name, 1, 1, 1)
    GameTooltip:AddLine("Level " .. (e.level > 0 and e.level or "??") .. " " .. (e.race or "") .. " " .. (e.className or ""), 0.9, 0.9, 0.9)
    GameTooltip:AddLine(math.floor((e.hp or 1) * 100 + 0.5) .. "% health" .. (e.yards and ", " .. e.yards .. " yards" or ""), 0.9, 0.9, 0.9)
    if e.stealth then GameTooltip:AddLine(e.stealth, 1, 0.25, 0.25) end
    GameTooltip:AddLine(e.visible and "In view" or "Seen " .. math.floor(GetTime() - e.seenAt) .. " s ago", 0.7, 0.7, 0.7)
    GameTooltip:Show()
end
local function Row(i)
    local r = CreateFrame("Button", nil, f)
    A.UnitButton(r)
    r:SetWidth(194)
    r:SetHeight(18)
    r:SetPoint("TOPLEFT", f, "TOPLEFT", 3, -20 - (i - 1) * 20)
    r.health = CreateFrame("StatusBar", nil, r)
    r.health:SetStatusBarTexture(A.GLOSS)
    r.health:SetAllPoints(r)
    r.health:SetMinMaxValues(0, 1)
    A.Surface(r, 0.7)
    r.name = A.Text(r.health, 12)
    r.name:SetPoint("LEFT", r, "LEFT", 4, 0)
    r.yards = A.Text(r.health, 11)
    r.yards:SetPoint("RIGHT", r, "RIGHT", -4, 0)
    r:SetScript("OnClick", function()
        local e = r.entry
        if e and not e.sample then A.Select(e.name, e.guid, GetMouseButtonClicked()) end
    end)
    r:SetScript("OnEnter", function() hovered = true; Tooltip(r) end)
    r:SetScript("OnLeave", function()
        hovered = false
        GameTooltip:Hide()
        if waits then Draw() end
    end)
    rows[i] = r
    return r
end

-- What Track.lua draws with: one enemy's row, his health, his yards, his coming and going.
local function RowOf(e)
    local r = e.row
    return r and r.entry == e and r or nil
end
function S.Row(e)
    local r = RowOf(e)
    if not r then return end
    local cc = e.class and RAID_CLASS_COLORS[e.class]
    r.health:SetStatusBarColor(cc and cc.r or 0.5, cc and cc.g or 0.5, cc and cc.b or 0.5)
    r.health:SetValue(e.hp or 1)
    r.name:SetText(e.label)
    r.yards:SetText(e.visible and A.YardText(e.yards, e.blocked) or "")
    r:SetAlpha((e.visible or GetTime() - e.seenAt < DIM) and 1 or 0.45)
    if r.bound ~= e.guid then r.bound = e.guid; A.Bind(r, e.guid) end
end
function S.Health(e)
    local r = RowOf(e)
    if r then r.health:SetValue(e.hp) end
end
function S.Yards(e)
    local r = RowOf(e)
    if r then r.yards:SetText(e.visible and A.YardText(e.yards, e.blocked) or "") end
end
function S.Title() end
-- The list shows the yards of whoever is in view, while it works.
function S.Looks() return active end

local SAMPLES = { { "Leuka", "PALADIN", 60 }, { "Zoe", "ROGUE", 58 }, { "Caelwynn-NZ", "MAGE", 60 } }
for i, s in ipairs(SAMPLES) do
    SAMPLES[i] = { sample = true, name = s[1], label = s[3] .. "  " .. A.StripRealm(s[1]), class = s[2], level = s[3],
        hp = 1 - i * 0.2, seenAt = 0, visible = i < 3, yards = 20 * i }
end
-- The list holds still under the mouse: a redraw waits for it to leave.
Draw = function()
    waits = hovered
    if hovered then return end
    local from = A.previewing and SAMPLES or list
    local shown = (A.previewing or active) and A.place == "world" and math.min(#from, world.spyRows) or 0
    for i = 1, math.max(shown, #rows) do
        local r, e = rows[i] or Row(i), i <= shown and from[i] or nil
        r.entry = e
        if e then e.row = r; S.Row(e) end
        r:SetShown(e and true or false)
    end
    f.title:SetText("Spy  " .. #from)
    f:SetHeight(24 + shown * 20)
    f:SetShown(shown > 0)
end

-- Who is out of view dims after 5 s and leaves after 30: one timer at the next of them.
local expiry
local function Expire()
    if expiry then expiry:Cancel(); expiry = nil end
    local now, soonest = GetTime(), nil
    for i = #list, 1, -1 do
        local e = list[i]
        local away = not e.visible and now - e.seenAt
        if away and away >= FORGET then
            T.Remove(e)
        elseif away then
            local left = (away < DIM and DIM or FORGET) - away
            if not soonest or left < soonest then soonest = left end
        end
    end
    if soonest then expiry = C_Timer.NewTimer(soonest + 0.05, Expire) end
    Draw()
end
function S.Seen(e)
    e.seenAt = GetTime()
    Expire()
end
close:SetScript("OnClick", function()
    T.Clear()
    Expire()
end)

-- A sighting: an attackable player, not of your group. A full list makes room
-- only from someone unseen a while.
local function See(unit, guid)
    if not (UnitIsPlayer(unit) and UnitCanAttack("player", unit)) then return false end
    local name = UnitName(unit)
    if not name or name == UNKNOWNOBJECT or A.InGroup(name) then return false end
    guid = guid or UnitGUID(unit)
    local now, e = GetTime(), byGUID[guid]
    if e then
        e.seenAt = now
        return true
    end
    if #list >= KEEP then
        local last = list[#list]
        if last.visible or now - last.seenAt < DIM then return true end
        T.Remove(last)
    end
    local level = UnitLevel(unit) or 0
    e = { name = name, level = level, seenAt = now, race = UnitRace(unit), label = (level > 0 and level or "??") .. "  " .. A.StripRealm(name) }
    e.className, e.class = UnitClass(unit)
    for i = #list, 1, -1 do list[i + 1] = list[i] end
    list[1] = e
    -- Found in view: what he does now, hidden already too (a rogue in stealth walking up
    -- to you brings no new aura, so only this read tells).
    T.Learn(e, guid)
    if world.sounds then PlaySound("MapPing") end
    Expire()
    return true
end

-- Plates that wait: a name not cached yet, or a player not attackable yet,
-- read again on their own UNIT_NAME_UPDATE or UNIT_FLAGS (### Unit tokens (nameplateN);
-- a plate gets every unit event, his PvP flag's too: ClassicAPI src/unit/TokenEvents.cpp).
local plates, waiting, tokens = CreateFrame("Frame"), {}, {}
local function Waiting()
    for i = #tokens, 1, -1 do tokens[i] = nil end
    for token in pairs(waiting) do tokens[#tokens + 1] = token end
    for _, event in ipairs({ "UNIT_NAME_UPDATE", "UNIT_FLAGS" }) do
        if #tokens > 0 then plates:RegisterUnitEvent(event, unpack(tokens)) else plates:UnregisterEvent(event) end
    end
end
local function Wait(token, on)
    if waiting[token] ~= on then waiting[token] = on; Waiting() end
end
local function Plate(token)
    if See(token) then return Wait(token, nil) end
    if UnitIsPlayer(token) and (UnitName(token) == UNKNOWNOBJECT or UnitFactionGroup(token) ~= UnitFactionGroup("player")) then
        Wait(token, true)
    end
end
-- A far caster or aura: players only (### C_PlayerInfo.GUIDIsPlayer(guid)), one look
-- per GUID. A dead enemy cannot be attacked but is still one: looked at again.
local notEnemy = {}
local function Far(guid)
    if byGUID[guid] or notEnemy[guid] or not C_PlayerInfo.GUIDIsPlayer(guid) then return end
    if not See(guid, guid) and UnitExists(guid) and not UnitIsDeadOrGhost(guid) then notEnemy[guid] = true end -- vanillaforge-ignore: visibility-polled (one look per far GUID)
end
local ON = {
    NAME_PLATE_UNIT_ADDED = Plate,
    NAME_PLATE_UNIT_REMOVED = function(token) Wait(token, nil) end,
    PLAYER_TARGET_CHANGED = function() See("target") end,
    UPDATE_MOUSEOVER_UNIT = function() See("mouseover") end,
    PLAYER_FOCUS_CHANGED = function() See("focus") end,
    SPELL_GO_OTHER = function(_, _, caster) Far(caster) end,
    -- Only a newly added stealth aura (state 0).
    BUFF_ADDED_OTHER = function(guid, _, spell, _, _, _, change)
        if change == 0 and T.Hides(spell) then
            Far(guid)
            T.Hid(guid, spell)
        end
    end,
}
plates:SetScript("OnEvent", function(_, event, a1, a2, a3, a4, a5, a6, a7)
    (ON[event] or Plate)(a1, a2, a3, a4, a5, a6, a7)
end)

-- Spy works in the open world with its switch on.
local function Wanted() return world.spy and A.zone.place == "world" and not A.zone.raid or false end
local function Sync()
    local on = Wanted()
    table.wipe(waiting)
    table.wipe(notEnemy)
    Waiting()
    for event in pairs(ON) do
        if on then plates:RegisterEvent(event) else plates:UnregisterEvent(event) end
    end
    if active and not on and A.zone.place == "world" then T.Clear() end -- a match has cleared it (Track.lua)
    active = on
    if on then Expire() else
        if expiry then expiry:Cancel(); expiry = nil end
        Draw()
    end
end
A.OnZone(Sync)
A.OnPlace(function() if active ~= Wanted() then Sync() else Draw() end end)
