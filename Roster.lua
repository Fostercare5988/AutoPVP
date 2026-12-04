-- AutoPVP roster: who is on the other team. The scoreboard names them (the
-- battleground's, corrected by what you can attack, as mixed teams put both factions on
-- each side; the arena's from the moment the gates open), and every token that shows a
-- player is looked at. Arena.lua adds the search before the gates.
local _, A = ...
local T = A.Track
local R = {}
A.Roster = R
local list, byGUID = T.list, T.byGUID
local byName, classes, friendly = {}, {}, {}

-- An arena's names can carry a realm on one list and none on another ("Duskfang-NZ",
-- OctoArenaFrames' notes): one key there, lower case, no suffix.
local function Key(name) return A.zone.arena and string.lower(A.StripRealm(name)) or name end
R.Key = Key
function R.Find(name) return byName[Key(name)] end
function R.Add(name)
    A.Log("named", name)
    local e = { name = name, class = classes[Key(name)] }
    list[#list + 1] = e
    byName[Key(name)] = e
    A.Rows.Dirty()
    return e
end
local function Remove(e)
    byName[Key(e.name)] = nil
    T.Remove(e)
    A.Rows.Dirty()
end
-- how: where he was found (a unit token, "event", "owner", "cycle"), for the arena's match log.
function R.Learn(e, guid, how)
    A.Log("id", e.name .. " via " .. tostring(how) .. ", attackable " .. (UnitCanAttack("player", guid) and "yes" or "no"))
    T.Learn(e, guid)
    A.Rows.Dirty()
end
-- A name that can be an enemy's: not yours, not your group's, and one the client has.
function R.Other(name)
    return name and name ~= UNKNOWNOBJECT and not A.InGroup(name) and Key(name) ~= Key(UnitName("player"))
end

-- GAP: no event when the other team's roster changes; the scoreboard is asked on
-- our own events. A DLL should fire when the battleground's player list changes.
-- The window's tabs filter the list by faction (WorldStateFrame.lua:650): every row is asked for.
function R.AskScores()
    SetBattlefieldScoreFaction(nil)
    RequestBattlefieldScoreData()
end
local asked = false
local function AskSoon()
    if asked or not A.zone.match then return end
    asked = true
    C_Timer.After(1, function() asked = false; if A.zone.match then R.AskScores() end end)
end

-- A unit seen through a token or GUID. In a battleground an enemy is one you can attack;
-- a living player you cannot is a teammate of the other faction (a corpse or a ghost
-- cannot be attacked either: a killed carrier left the frames until he was seen alive
-- again, 2026-11-24). In an arena every player not of your group is one, attackable or
-- not (behind the gates the other team is not hostile yet, 2026-11-24), and totems and
-- pets lead to their owner.
local function Sight(unit, how)
    if A.Arena.over or not UnitExists(unit) then return end
    if not UnitIsPlayer(unit) then
        if A.zone.arena then A.Pets.Sight(unit) end
        return
    end
    local name = UnitName(unit)
    if not R.Other(name) then return end
    local e = R.Find(name)
    if A.zone.match then
        if not UnitCanAttack("player", unit) then
            if e and not UnitIsDeadOrGhost(unit) then friendly[name] = true; Remove(e) end
            return
        end
        friendly[name] = nil
        if not e then AskSoon() end
    end
    e = e or R.Add(name)
    e.seen = true
    e.class = e.class or select(2, UnitClass(unit))
    e.race = e.race or select(2, UnitRace(unit))
    local guid = UnitGUID(unit)
    if guid and e.guid ~= guid then R.Learn(e, guid, how or (string.find(unit, "^0x") and "event" or unit)) end
end
R.Sight = Sight

-- A name with no GUID yet: his token while he is in view, else the game's memory of
-- names (### C_PlayerCache.GetPlayerInfoByName: players near you or met this
-- session, "Name-Realm" too). With his GUID his row follows him the moment he comes
-- into view (### UNIT_VISIBILITY_CHANGED, by GUID), not at the next sighting (the
-- match log, 2026-11-29: named at the gates, followed 15 to 31 s later).
function R.Resolve(e, how)
    if e.guid then return end
    local unit = A.Token(e.name)
    if unit and UnitIsPlayer(unit) then return Sight(unit, how) end
    local _, class, _, race, _, _, _, guid = C_PlayerCache.GetPlayerInfoByName(e.name)
    if guid and not byGUID[guid] and not A.Ours(guid) then
        e.class, e.race = e.class or class, e.race or race
        R.Learn(e, guid, "name memory")
    end
end

-- The scoreboard: 9 returns, the class an English name (KP-39; WorldStateFrame.lua:477).
local listed = {}
local function ReadScores()
    local arena, rows = A.zone.arena, GetNumBattlefieldScores()
    if arena and A.Arena.Ended(rows) then return end
    local theirs, n = A.MySide() == "Horde" and 1 or 0, 0
    table.wipe(listed)
    for i = 1, rows do
        local name, _, _, _, _, faction, _, race, class = GetBattlefieldScore(i)
        if name and name ~= "" then
            classes[Key(name)] = class and string.upper(class) or nil
            if (arena or faction == theirs and not friendly[name]) and R.Other(name) then
                n = n + 1
                local e = R.Find(name) or R.Add(name)
                e.class, e.race, e.scored = classes[Key(name)] or e.class, e.race or race, true
                listed[e] = true
                R.Resolve(e, "scores")
            end
        end
    end
    if arena then
        A.Arena.Counted(n)
    else
        for i = #list, 1, -1 do
            local e = list[i]
            if e.scored and not e.seen and not listed[e] then Remove(e) end
        end
    end
    A.Rows.Dirty()
end

-- The battleground's dead: back at the healer's wave unless the body still lies in
-- view; a guessed wave revives nobody.
local waveTimer, guessedWave
local function AtWave()
    waveTimer = nil
    for _, e in ipairs(list) do
        if e.dead and not guessedWave and not (e.guid and UnitIsVisible(e.guid)) then
            e.dead, e.hp = nil, 1
            T.Draw(e)
        end
    end
    R.WaveMoved()
    A.Rows.Title()
end
function R.WaveMoved()
    if waveTimer then waveTimer:Cancel(); waveTimer = nil end
    local at, guessed = A.NextWave()
    local any = false
    for _, e in ipairs(list) do
        if e.dead then any = true; A.Rows.Row(e) end
    end
    if any and at then
        guessedWave = guessed
        waveTimer = C_Timer.NewTimer(at - GetTime(), AtWave)
    end
end

-- Your team's targets and your own: a token seen is looked at.
local units = CreateFrame("Frame")
local ON = {
    UPDATE_BATTLEFIELD_SCORE = function()
        ReadScores()
        A.Queue.CheckEnd()
    end,
    NAME_PLATE_UNIT_ADDED = function(unit) Sight(unit) end,
    PLAYER_TARGET_CHANGED = function()
        Sight("target", A.Arena.looking)
        T.Selection()
    end,
    PLAYER_FOCUS_CHANGED = function()
        Sight("focus")
        T.Selection()
    end,
    UPDATE_MOUSEOVER_UNIT = function() Sight("mouseover") end,
    UNIT_TARGET = function(unit)
        Sight(T.TARGET[unit] or unit)
        T.Recount()
    end,
    UNIT_VISIBILITY_CHANGED = T.Recount,
    RAID_TARGET_UPDATE = T.Marks,
    GROUP_ROSTER_UPDATE = function()
        if A.zone.arena then return A.Arena.Group() end
        for i = #list, 1, -1 do
            if A.InGroup(list[i].name) then Remove(list[i]) end
        end
        AskSoon()
        T.Recount()
    end,
}
local OF_GROUP = { UNIT_TARGET = true, UNIT_VISIBILITY_CHANGED = true }
units:SetScript("OnEvent", function(_, event, a1) ON[event](a1) end)

-- The scoreboard's names in class colour, the realm left off. The stock update
-- writes every name each time it runs (WorldStateFrame.lua:493), so each is
-- written again after it.
local regions = {}
hooksecurefunc("WorldStateScoreFrame_Update", function()
    A.Queue.CheckEnd()
    local offset = FauxScrollFrame_GetOffset(WorldStateScoreScrollFrame)
    for i = 1, MAX_WORLDSTATE_SCORE_BUTTONS do
        local name, _, _, _, _, _, _, _, class = GetBattlefieldScore(offset + i)
        regions[i] = regions[i] or _G["WorldStateScoreButton" .. i .. "NameButtonName"]
        if name and name ~= "" and regions[i] then
            regions[i]:SetText(A.Colored(name, class and string.upper(class)))
        end
    end
end)

-- The list was emptied for a new place (Track.lua).
function R.Reset()
    for _, t in ipairs({ byName, classes, friendly }) do table.wipe(t) end
    if waveTimer then waveTimer:Cancel(); waveTimer = nil end
end
A.OnZone(function()
    for event in pairs(ON) do
        if not A.zone.pvp then units:UnregisterEvent(event)
        elseif OF_GROUP[event] then units:RegisterUnitEvent(event, unpack(T.GROUP))
        else units:RegisterEvent(event) end
    end
    if A.zone.match then R.AskScores() end
end)
