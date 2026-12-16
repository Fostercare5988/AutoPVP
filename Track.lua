-- AutoPVP tracking: the one list of enemies (the other team in a match, the players
-- around you outside them) and what each is doing, by GUID. The engine drops every other
-- unit's events before Lua runs (### frame:RegisterGUIDEvent), so nothing here is polled
-- except the distance look (gap 1, Core.lua). Numbers are octowow.st/db's (servers/octowow.md).
local _, A = ...
local T = { list = {}, byGUID = {} }
A.Track = T
local list, byGUID = T.list, T.byGUID
-- 1 the open world, 2 a battleground, 3 an arena: each asks for more than the one before.
local mode = 1
-- Who draws: Spy's list or the enemy frame (Row, Health, Yards, Seen and Title of each).
local view

-- What hides an enemy: auras by spell ID (octowow.st/db, 2026-10-21): Stealth ranks,
-- Vanish's auras 11327/11329, Prowl ranks, Shadowmeld, the potions and the cloak; and the
-- casts 1856/1857 Vanish. A cast reaches us while he is still in view; his aura often
-- does not, as he leaves view the same moment.
local HIDES = { [1784] = "STEALTH", [1785] = "STEALTH", [1786] = "STEALTH", [1787] = "STEALTH",
    [11327] = "VANISH", [11329] = "VANISH", [1856] = "VANISH", [1857] = "VANISH",
    [5215] = "PROWL", [6783] = "PROWL", [9913] = "PROWL",
    [20580] = "MELD", [3680] = "INVIS POT", [11392] = "INVIS POT", [4079] = "CLOAK" }
T.LABEL = { STEALTH = "|cffc7b5ffSTEALTH|r", PROWL = "|cffd2c2ffPROWL|r", VANISH = "|cffd2c2ffVANISH|r",
    MELD = "|cffc7b5ffMELD|r", ["INVIS POT"] = "|cff00ffffINVIS POT|r", CLOAK = "|cff00ffffCLOAK|r",
    INVIS = "|cff00ffffINVIS|r" }
-- Any other spell whose aura is stealth or invisibility hides him too, read from
-- the client's spell data (### C_Spell.GetSpellEffectInfo, auraName), so every
-- rank and the server's own spells count (OctoWoW's Spiritwalk racial: 12 s
-- invisible; the player, 2026-11-30: "when I find stealthers or invis or prowl
-- targets, nothing happens"). A passive is no hiding (### C_Spell.IsSpellPassive).
-- Aura codes 16 (SPELL_AURA_MOD_STEALTH) and 18 (SPELL_AURA_MOD_INVISIBILITY):
-- vmangos SpellAuraDefines.h, the core NamPower's EVENTS.md links.
local function Hides(spell)
    if not spell then return nil end
    if HIDES[spell] == nil then
        HIDES[spell] = false
        if not C_Spell.IsSpellPassive(spell) then
            for _, fx in ipairs(C_Spell.GetSpellEffectInfo(spell) or {}) do
                if fx.auraName == 16 then HIDES[spell] = "STEALTH" elseif fx.auraName == 18 then HIDES[spell] = "INVIS" end
            end
        end
    end
    return HIDES[spell] or nil
end
T.Hides = Hides
-- How long a hiding lasts when its end is not seen: an invisibility's or a cloak's own
-- time (NamPower GetSpellDuration, base). A stealth has none.
local TIMED = { INVIS = true, ["INVIS POT"] = true, CLOAK = true }
local function Timed(spell, label)
    local ms = TIMED[label] and GetSpellDuration(spell, 1)
    return ms and ms > 0 and ms / 1000 or nil
end
-- The PvP trinket (52317 Insignia, all crowd control) and the Immune effects: 3 min (confirmed in play).
local TRINKET = { [52317] = true, [5579] = true, [23273] = true, [23274] = true, [23276] = true, [23277] = true }
-- The racials used in a fight (octowow.st/db ?spells=-4, 2026-11-14), each with the
-- client's own cooldown in seconds (NamPower GetSpellRecField; Shadowmeld's is its category's).
T.RACIAL = {}
for _, spell in ipairs({ 20600, 20594, 20580, 20589, 20572, 7744, 20549, 20554, 26296, 26297 }) do
    T.RACIAL[spell] = math.max(GetSpellRecField(spell, "recoveryTime") or 0,
        GetSpellRecField(spell, "categoryRecoveryTime") or 0) / 1000
end

-- Every change of his stealth, view or death is drawn: the stealth card's look.
local function Draw(e)
    A.Stealth.Detect(e)
    view.Row(e)
end
T.Draw = Draw

-- Whom he targets (### Unit tokens (GUID literals): "0x...target"), read when he
-- comes into view and on each UNIT_TARGET by his GUID (a unit with no token gets it too:
-- ClassicAPI src/unit/TokenEvents.cpp, "GUIDs").
local function Aim(e)
    local g = e.visible and UnitGUID(e.guid .. "target") or nil
    if g == e.aim then return end
    e.aim = g
    view.Row(e)
    view.Title()
end

-- Where an enemy who can hide was last in view (### UnitPosition(unit), the
-- C_PlayerInfo one: SuperWoW's global has another shape). Kept a minute.
local POS, LAST_FOR = C_PlayerInfo.UnitPosition, 60
local function Spot(e, unit)
    local x, y = POS(unit)
    if x then e.lastX, e.lastY = x, y end
end
local InView
-- The yards, a text written only when the whole yard changes, and those to a hidden
-- enemy's last spot; in a battleground who is within 80 of you.
local function Range()
    local now, px, py = GetTime(), nil, nil
    local aged, moved = false, false
    for _, e in ipairs(list) do
        if e.visible then
            if e.stealth or mode == 3 then Spot(e, e.guid) end
        elseif e.lastX and e.hiddenAt then
            local n
            if now - e.hiddenAt < LAST_FOR then
                if not px then px, py = POS("player") end
                if px then
                    local dx, dy = px - e.lastX, py - e.lastY
                    n = math.floor(math.sqrt(dx * dx + dy * dy) + 0.5)
                end
            else
                e.lastX, aged = nil, true
            end
            if n ~= e.lastYards then e.lastYards = n; view.Yards(e) end
        end
        local yards = e.visible and A.Yards(e.guid, true)
        local n = yards and math.floor(yards + 0.5) or nil
        local blocked = e.blocked or false
        if not n then blocked = false
        elseif A.lookTick % 5 == 0 or e.blocked == nil then blocked = A.Blocked(e.guid) end
        if n ~= e.yards or blocked ~= e.blocked then
            e.yards, e.blocked = n, blocked
            if e.visible then view.Yards(e) end
        end
        local near = mode == 2 and n and n <= 80 or nil
        if near ~= e.inRange then e.inRange, moved = near, true; view.Row(e) end
    end
    if moved then view.Title() end
    if aged then InView() end
end
-- The look runs only while somebody is in view or a hidden one's spot is fresh, and
-- the frame or the list shows what it finds: a switch turned off stops its work.
InView = function()
    local now = GetTime()
    if view.Looks() then
        for _, e in ipairs(list) do
            if e.visible or e.lastX and e.hiddenAt and now - e.hiddenAt < LAST_FOR then
                return A.WatchDistance("enemies", Range)
            end
        end
    end
    A.WatchDistance("enemies", nil)
end

-- quick: a health event, the busiest of a fight. It writes the bar and the
-- percent, and the whole row only when he died, rose or feigns.
local function Health(e, quick)
    local g = e.guid
    local max = UnitHealthMax(g)
    if max and max > 0 then e.hp = UnitHealth(g) / max end
    -- A hunter feigning death is alive (### UnitIsFeignDeath(unit); UNVERIFIED on
    -- OctoWoW): FEIGN on his row, no wave countdown, still counted.
    local feign = UnitIsFeignDeath(g) and true or nil
    local dead = not feign and UnitIsDeadOrGhost(g) and true or nil
    if quick and feign == e.feign and dead == e.dead then return view.Health(e) end
    local died = dead and not e.dead
    e.feign = feign
    if dead ~= e.dead then
        e.dead = dead
        if died then e.castTo, e.stealth, e.hiddenAt, e.lastX, e.lastYards = nil, nil, nil, nil, nil end
        view.Title()
    end
    Draw(e)
    if died and mode == 2 then A.Roster.WaveMoved() end
end

-- Stealth ----------------------------------------------------------------------
-- hid: he hid just now (a cast, an aura added, a combat event), not a stealth found
-- on him as he came into view. One who hides in your view leaves it a moment later
-- unless you see through it: the card waits that moment (Stealth.lua).
local function Stealth(e, label, id, seconds, spell, hid)
    if e.stealth ~= label then A.Log("stealth", e.name .. " " .. label .. " " .. tostring(spell) .. (e.visible and ", in view" or "")) end
    if hid and e.visible and not e.stealth then e.hidAt = GetTime() end
    e.stealth, e.stealthID, e.stealthSpell, e.stealthSeen = label, id, spell or e.stealthSpell, GetTime()
    if e.stealthTimer then e.stealthTimer:Cancel(); e.stealthTimer = nil end
    if seconds then
        e.stealthTimer = C_Timer.NewTimer(seconds, function() e.stealthTimer = nil; e.stealth = nil; Draw(e) end)
    end
    if e.visible then Spot(e, e.guid) end
    Draw(e)
end
-- The combat events' word that a known enemy hid, in view or not.
function T.Hid(guid, spell)
    local e = byGUID[guid]
    local label = e and not e.dead and Hides(spell)
    if not label then return end
    -- Already so: the cast, the aura and the event are one stealth.
    if e.stealth == label and e.stealthSeen and GetTime() - e.stealthSeen < 2 then return end
    Stealth(e, label, e.stealthID, Timed(spell, label), spell, true)
end
-- A hidden enemy who acts on one of you: he is there now.
function T.Spotted(e, unit)
    Spot(e, unit)
    if not e.visible then e.hiddenAt = GetTime() end
    Draw(e)
    InView()
end
local function Unstealth(e)
    if e.stealthTimer then e.stealthTimer:Cancel(); e.stealthTimer = nil end
    e.stealth, e.stealthID, e.stealthSpell = nil, nil, nil
    Draw(e)
end

local function Trinket(e)
    local now = GetTime()
    if e.trinketAt and now - e.trinketAt < 5 then return end -- the aura and the cast report one use
    e.trinketAt = now
    Draw(e)
end
-- An aura on him. seen: up when he came into view, so its start is not known.
local function Aura(e, a, seen)
    if mode == 3 then
        A.Spells.Aura(e, a, seen)
        if not seen then A.Stealth.Drink(e, a) end
    elseif mode == 2 then
        A.Carriers.Aura(e.name, e.guid, a.spellId, a.auraInstanceID)
    end
end
-- Coming into view: the auras read once; what holds him only in an arena. hid: a
-- full update while he is in view, so a stealth found is one he took just now.
local slots, buf = {}, {} -- buf: one aura table, filled at each read
local FILTERS = { "HELPFUL", "HARMFUL" }
local function AllAuras(e, hid)
    local found, instance
    if mode == 3 then A.Spells.Clear(e) end
    for i = 1, mode == 3 and 2 or 1 do
        C_UnitAuras.GetAuraSlots(e.guid, FILTERS[i], nil, nil, slots)
        for j = 1, slots.n do
            local a = C_UnitAuras.GetAuraDataBySlot(e.guid, slots[j], buf)
            if a then
                if Hides(a.spellId) then found, instance = a.spellId, a.auraInstanceID end
                Aura(e, a, true)
            end
        end
    end
    if found then
        local label = Hides(found)
        Stealth(e, label, instance, Timed(found, label), found, hid)
    elseif e.stealth then
        -- In view with no hiding aura listed: the log tells whether the game lists
        -- a seen stealther's aura at all.
        if e.visible then A.Log("stealth", e.name .. " in view, no stealth aura listed") end
        Unstealth(e)
    end
end
local function Auras(e, info)
    -- A full update holds no lists: read every aura again (### UNIT_AURA_DELTA event).
    if info.isFullUpdate then return AllAuras(e, true) end
    local added, removed = info.addedAuraInstanceIDs, info.removedAuraInstanceIDs
    for i = 1, added and #added or 0 do
        local a = C_UnitAuras.GetAuraDataByAuraInstanceID(e.guid, added[i], buf)
        if a then
            local label = Hides(a.spellId)
            if label then Stealth(e, label, added[i], Timed(a.spellId, label), a.spellId, true) end
            if TRINKET[a.spellId] then Trinket(e) end
            Aura(e, a)
        end
    end
    for i = 1, removed and #removed or 0 do
        if removed[i] == e.stealthID then Unstealth(e) end
        A.Spells.Removed(e, removed[i])
    end
    -- Hidden by a cast whose aura never reached us: an aura going is the time to look.
    if removed and e.stealth and not e.stealthID then AllAuras(e) end
end

-- Casts ------------------------------------------------------------------------
-- The cast bars' switch: off, a cast starts no timer and draws no row; its events come
-- only for Arathi Basin's flag watch ("Opening" casts, Follow).
local function Bars()
    local s = A.zone.set
    return s.show and s.casts
end
local function Cast(e, channel)
    local name, icon, start, finish, locked, _
    if channel then
        name, _, icon, start, finish, _, locked = C_Spell.UnitChannelInfo(e.guid)
    else
        name, _, icon, start, finish, _, _, locked = C_Spell.UnitCastingInfo(e.guid)
    end
    if not (name and start and finish) then return end
    e.castName, e.castIcon, e.castFrom, e.castTo, e.channel, e.castLocked = name, icon, start / 1000, finish / 1000, channel, locked
    if not channel and string.find(name, "^Opening") then A.FlagWatch.Opening(e) end
    if not Bars() then return end
    -- A cast with no stop leaves at its end.
    if e.castTimer then e.castTimer:Cancel() end
    e.castDone = e.castDone or function() e.castTimer = nil; Draw(e) end
    e.castTimer = C_Timer.NewTimer(math.max(0, e.castTo - GetTime()) + 0.1, e.castDone)
    Draw(e)
end
local function StopCast(e)
    e.castTo = nil
    if e.opening then A.FlagWatch.Stopped(e) end
    if Bars() then Draw(e) end
end

local HANDLE = {
    UNIT_HEALTH = function(e) Health(e, true) end,
    UNIT_AURA_DELTA = Auras,
    UNIT_VISIBILITY_CHANGED = function(e, visible)
        e.visible = visible and true or nil
        if visible then
            e.hiddenAt, e.lastYards = nil, nil
            -- His auras before anything is drawn: a stealth he left out of view
            -- popped the card and its sound for a moment (the player, 2026-12-06).
            AllAuras(e)
            Health(e)
            if mode == 3 then Aim(e) end
        else
            -- In the arena log, the time from his hide to here: what the card waits.
            if e.stealth then A.Log("stealth", e.name .. " out of view") end
            e.castTo, e.yards, e.aim, e.inRange = nil, nil, nil, nil
            Spot(e, e.guid)
            if not e.dead and (e.stealth or mode == 3) then e.hiddenAt = GetTime() end
            Draw(e)
        end
        view.Seen(e)
        view.Title()
        InView()
    end,
    UNIT_SPELLCAST_START = function(e) Cast(e, false) end,
    UNIT_SPELLCAST_CHANNEL_START = function(e) Cast(e, true) end,
    UNIT_SPELLCAST_STOP = StopCast,
    UNIT_SPELLCAST_INTERRUPTED = StopCast,
    UNIT_SPELLCAST_CHANNEL_STOP = StopCast,
    UNIT_SPELLCAST_SUCCEEDED = function(e, _, spell)
        local label = Hides(spell)
        if label then Stealth(e, label, e.stealthID, Timed(spell, label), spell, true) end
        if TRINKET[spell] then
            Trinket(e)
        elseif T.RACIAL[spell] then
            e.racial, e.racialAt = spell, GetTime()
            Draw(e)
        elseif mode == 3 then
            A.Spells.Cast(e, spell)
        end
    end,
    UNIT_TARGET = Aim,
    UNIT_POWER_UPDATE = function(e) A.Rows.Power(e) end,
}
-- The first mode that needs it.
local NEEDS = { UNIT_HEALTH = 1, UNIT_AURA_DELTA = 1, UNIT_VISIBILITY_CHANGED = 1, UNIT_TARGET = 3, UNIT_POWER_UPDATE = 3 }
local BAR = { UNIT_SPELLCAST_START = true, UNIT_SPELLCAST_CHANNEL_START = true, UNIT_SPELLCAST_STOP = true,
    UNIT_SPELLCAST_INTERRUPTED = true, UNIT_SPELLCAST_CHANNEL_STOP = true }
local watch = CreateFrame("Frame")
watch:SetScript("OnEvent", function(_, event, guid, a2, a3)
    local e = byGUID[guid]
    if e then HANDLE[event](e, a2, a3) end
end)
-- Registered again once per frame when the GUIDs change (each call replaces the list).
local guids, following = {}, nil
local function Follow()
    if following then following:Cancel(); following = nil end
    for i = #guids, 1, -1 do guids[i] = nil end
    for _, e in ipairs(list) do
        if e.guid then guids[#guids + 1] = e.guid end
    end
    local s = A.zone.set
    local power = s.show and s.power -- the power bar's switch stops its event too
    local casts = Bars() or s.flagWatch -- and the cast bars' theirs
    for event in pairs(HANDLE) do
        if #guids > 0 and mode >= (NEEDS[event] or 2) and (event ~= "UNIT_POWER_UPDATE" or power)
            and (casts or not BAR[event]) then
            watch:RegisterGUIDEvent(event, unpack(guids))
        else
            watch:UnregisterGUIDEvent(event)
        end
    end
end
local function FollowSoon()
    if not following then following = C_Timer.NewTimer(0, Follow) end
end

-- The list ----------------------------------------------------------------------
-- His GUID is known: what he is doing now, and from here on.
function T.Learn(e, guid)
    if e.guid then byGUID[e.guid] = nil end
    e.guid, byGUID[guid] = guid, e
    e.visible = UnitIsVisible(guid) and true or nil
    if e.visible then
        AllAuras(e)
        Health(e)
        if mode == 3 then Aim(e) end
    end
    e.mark = GetRaidTargetIndex(guid)
    if mode == 2 then A.Carriers.Learn(e.name, guid) end
    FollowSoon()
    InView()
    Draw(e)
end
local function Gone(e)
    if e.guid then byGUID[e.guid] = nil end
    A.Stealth.Undetect(e)
    A.Spells.Reset(e)
end
-- Shifted by hand: table.remove stops shrinking a table grown by t[#t + 1]
-- (KNOWN_PATTERNS KP-65, seen in play).
function T.Remove(e)
    for i = 1, #list do
        if list[i] == e then
            for j = i, #list do list[j] = list[j + 1] end
            break
        end
    end
    Gone(e)
    FollowSoon()
end
function T.Clear()
    for i = #list, 1, -1 do
        Gone(list[i])
        list[i] = nil
    end
    FollowSoon()
    InView()
end

-- Who your group targets: one count per frame ---------------------------------------
local GROUP, TARGET = {}, {}
for i = 1, 4 do GROUP[#GROUP + 1] = "party" .. i end
for i = 1, 40 do GROUP[#GROUP + 1] = "raid" .. i end
for _, u in ipairs(GROUP) do TARGET[u] = u .. "target" end
T.GROUP, T.TARGET = GROUP, TARGET
local counts, counting = {}, nil
local function Count()
    counting = nil
    table.wipe(counts)
    local raid = IsInRaid()
    for i = raid and 5 or 1, raid and #GROUP or 4 do
        local g = UnitGUID(TARGET[GROUP[i]])
        if g then counts[g] = (counts[g] or 0) + 1 end
    end
    local mine = UnitGUID("target")
    if mine and not raid then counts[mine] = (counts[mine] or 0) + 1 end
    for _, e in ipairs(list) do
        local n = e.guid and counts[e.guid] or 0
        if n ~= (e.count or 0) then e.count = n; view.Row(e) end
    end
end
-- Only while a row shows the count: with the frame or its "Target count" switched off a
-- target change counts nothing and draws no row (a full redraw of each row whose count
-- changed, in Alterac Valley many a second). Switched on, it counts at once (OnPlace).
function T.Recount()
    local s = A.zone.set
    if not counting and s.show and s.targets then counting = C_Timer.NewTimer(0, Count) end
end
-- Your target or focus changed: only the borders that change are drawn (a sweep
-- look moves your target up to 15 times).
local function Edge(g)
    local e = g and byGUID[g]
    if e then A.Rows.Edge(e) end
end
function T.Selection()
    local target, focus = T.target, T.focus
    T.target, T.focus = UnitGUID("target"), UnitGUID("focus")
    if target ~= T.target then Edge(target); Edge(T.target) end
    if focus ~= T.focus then Edge(focus); Edge(T.focus) end
    T.Recount()
end
function T.Marks()
    for _, e in ipairs(list) do
        local mark = e.guid and GetRaidTargetIndex(e.guid)
        if mark ~= e.mark then e.mark = mark; view.Row(e) end
    end
end

-- Healers: one seen healing two players of his team with a spell that costs mana
-- (NamPower SPELL_HEAL_BY_OTHER; GetSpellRecField "powerType", "manaCost"), so a
-- bandage, a Health Funnel or a Mend Pet marks nobody: a role from what he does, as
-- BattleGroundEnemies shows one. Listened to in a match with the rows' switch on.
local MANA, healing = {}, CreateFrame("Frame")
local function Mana(spell)
    if MANA[spell] == nil then
        MANA[spell] = GetSpellRecField(spell, "powerType") == 0 and ((GetSpellRecField(spell, "manaCost") or 0) > 0
            or (GetSpellRecField(spell, "manaCostPercentage") or 0) > 0)
    end
    return MANA[spell]
end
healing:SetScript("OnEvent", function(_, _, target, caster, spell)
    local e = byGUID[caster]
    if not e or e.healer or target == caster or not Mana(spell) or not UnitIsPlayer(target) then return end
    e.heals = (e.heals or 0) + 1
    if e.heals >= 2 then
        e.healer = true
        view.Row(e)
    end
end)
local function Healers()
    if mode > 1 and A.zone.set.show and A.zone.set.healers then healing:RegisterEvent("SPELL_HEAL_BY_OTHER")
    else healing:UnregisterEvent("SPELL_HEAL_BY_OTHER") end
end

-- A match begins and ends at a loading screen, with an empty list. Outside matches a
-- loading screen fires no UNIT_VISIBILITY_CHANGED (### UNIT_VISIBILITY_CHANGED event):
-- who is still in view is read again, or the ones seen before a portal would stay
-- "in view", the card up and the look running, for good.
A.OnZone(function(fresh)
    local was = mode
    mode = A.zone.arena and 3 or A.zone.match and 2 or 1
    view = mode == 1 and A.Spy or A.Rows
    if mode ~= was or fresh and mode > 1 then
        if was == 3 then A.Arena.Remember() end
        T.Clear()
        T.target, T.focus = UnitGUID("target"), UnitGUID("focus")
        A.Roster.Reset()
    elseif fresh then
        for _, e in ipairs(list) do
            local visible = UnitIsVisible(e.guid) and true or nil
            if visible ~= e.visible then HANDLE.UNIT_VISIBILITY_CHANGED(e, visible) end
        end
    end
    Follow()
    Healers()
end)
-- A switch of the frame or the list changed.
A.OnPlace(function()
    if view then InView() end
    Healers()
    FollowSoon()
    T.Recount()
end)
