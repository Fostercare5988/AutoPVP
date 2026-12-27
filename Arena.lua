-- AutoPVP arena: the other team found from the moment you enter. The client gives no
-- arenaN units (the server sends your own team only, 2026-11-04), so every way it hears
-- of an enemy is used: the scoreboard and the server's TW_ARENA list for the names, then
-- for the unit his token, the nameplates already up, a player a combat or aura event
-- names, the owner of a totem or pet, your team's targets, the last team you met and
-- the game's own target cycles. Each step is written to the match log (db.arenaLog), which
-- settles the UNVERIFIED notes after a played match.
local _, A = ...
local db = A.db
local T, R = A.Track, A.Roster
local Z = {}
A.Arena = Z
local list, byGUID = T.list, T.byGUID

-- The last 8 matches, each source's answer and when (seconds after the loading screen).
-- Bounded: 80 lines a match.
local match
function A.Log(kind, text)
    if not match or #match.log >= 80 then return end
    match.log[#match.log + 1] = string.format("%.1f %s %s", GetTime() - match.start, kind, tostring(text))
end

-- How many the other team is: as many as yours until the scoreboard names them, which
-- it does for both teams the moment the gates open (servers/octowow.md, 2026-11-28). A
-- team that came in short leaves no slot to search for (a sweep kept moving your target
-- every 3 s all match). Yours is the most seen since the loading screen: the group fills
-- after it (seen in play 2026-11-30: "Enemies 1/1" in a 5v5, and the search stopped at
-- the first enemy), and a teammate who leaves still had an opposite number.
local size, most = nil, 0
local function Ourselves()
    most = math.max(most, GetNumGroupMembers(), 1) -- "### GetNumGroupMembers([groupType])": 0 solo
    return most
end
function Z.Size() return size or Ourselves() end
function Z.Counted(n)
    if n == 0 or n == size then return end
    size = n
    A.Log("team", n)
    A.Rows.Dirty()
end
-- The match is over once the game names a winner (GetBattlefieldWinner, as the score
-- window reads it, WorldStateFrame.lua:351). The group may be gone by then, and the
-- loading screen out still reads the arena: nobody new is taken in (Z.over).
function Z.Ended(rows)
    Z.over = Z.over or GetBattlefieldWinner() ~= nil
    if rows > 0 then A.Log("scores", rows .. " rows" .. (Z.over and ", match over" or "")) end
    return Z.over
end

-- The server's own list: "S2C_SCOREBOARD;winner;count;name|team|x:name|team|x"
-- (Turtle_ArenaUI.lua:276; delimiters ";" ":" "|"). Your row gives your team, any
-- other team's row is an enemy. The match log (read 2026-11-28): before the gates
-- it lists your team only, and both teams the moment they open (a minute after the
-- loading screen in seven of eight matches, 20 s after it in one), as the scoreboard does;
-- the answer comes 0.1 s after an ask: every 5 s, and each second around that minute.
local function Scoreboard(msg)
    local rows = msg and string.match(msg, "^S2C_SCOREBOARD;[^;]*;[^;]*;(.*)$")
    if not rows then return end
    A.Log("server", msg)
    local me, mine, n = R.Key(UnitName("player")), nil, 0
    for name, team in string.gmatch(rows, "([^|:]+)|([^|:]*)[^:]*") do
        if R.Key(name) == me then mine = team end
    end
    if not mine then return end
    for name, team in string.gmatch(rows, "([^|:]+)|([^|:]*)[^:]*") do
        if team ~= mine then
            n = n + 1
            if R.Other(name) and not R.Find(name) then R.Resolve(R.Add(name), "server") end
        end
    end
    Z.Counted(n)
end

-- Every player a combat or aura event names (NamPower EVENTS.md): looked at until he has
-- a row or is one of you. A dead one is looked at again alive, and so is one whose name
-- the client has not got yet ("Unknown": another realm's player at the start).
local known = {}
local function Named(guid, how)
    if not guid or known[guid] or not C_PlayerInfo.GUIDIsPlayer(guid) then return end
    if not byGUID[guid] then
        if not (UnitExists(guid) and UnitIsPlayer(guid)) or UnitIsDeadOrGhost(guid) then return end
        if not A.Ours(guid) then R.Sight(guid, how) end
    end
    if byGUID[guid] or A.Ours(guid) then known[guid] = true end
end
-- A caster that is no player: a totem pulsing its buff, a pet. Only a caster that is
-- a unit now counts: a buff a pet carried in from outside names nobody here.
local function Creature(guid)
    if not guid or known[guid] or C_PlayerInfo.GUIDIsPlayer(guid) or not UnitExists(guid) then return end
    known[guid] = true
    A.Pets.Sight(guid)
end
-- The owner of a pet or totem in view, he himself not (seen in play 2026-11-29:
-- before the gates two pet rows named Semersby and Qibby while their rows stayed
-- "?"). The game's name cache knows him by GUID out of view (### GetPlayerInfoByGUID):
-- his row has his name, class and race now and follows his GUID.
function Z.Owner(guid)
    if Z.over or byGUID[guid] then return end
    local _, class, _, race, _, name, realm = GetPlayerInfoByGUID(guid)
    -- A teammate from another realm is in your group as "Name-Realm" (A.InGroup tries both).
    if not R.Other(name and realm and realm ~= "" and name .. "-" .. realm or name) then return end
    local e = R.Find(name) or R.Add(name)
    e.class, e.race = e.class or class, e.race or race
    R.Learn(e, guid, "owner")
end

-- The nameplates (### NAME_PLATE_UNIT_ADDED, ### C_NamePlate.GetNamePlateGUIDs) look
-- all round, through walls only with UnitXP's UXP_ModernNameplateDistance off (it is on
-- by default). While the sweep runs, SuperWoW's NameplateRange (10 to 80 yards) is at
-- 80; it is put back when the team is found or you leave, and at the next login should
-- the game close in between (db.plateRange, Core.lua). Not ClassicAPI's
-- nameplateMaxDistance: SuperWoW's range "takes precedence" (its Features.md). Only
-- plates the player has switched on are drawn. Eight matches logged to 2026-12-15: no plate, cycle or Tab look found an
-- enemy before the gates opened (those known from the last match came into view as they
-- did); two pets or totems named their owners.
local REACH = 80 -- yards: the plates, UnitXP's cycle and the Tab look, while the search runs
local function Widen(on)
    if on and not db.plateRange then
        local range = GetCVar("NameplateRange")
        if not tonumber(range) or tonumber(range) >= REACH then return end
        db.plateRange = range
        SetCVar("NameplateRange", tostring(REACH))
        A.Log("plates", "range " .. range .. " to " .. REACH)
    elseif not on and db.plateRange then
        SetCVar("NameplateRange", db.plateRange)
        db.plateRange = nil
    end
end
-- Slots with no GUID yet: a name from the scoreboard waits until the client has
-- him, a slot nobody has filled waits for a sighting.
local function Missing()
    local n = math.max(0, Z.Size() - #list)
    for _, e in ipairs(list) do
        if not e.guid then n = n + 1 end
    end
    return n
end
-- Looks through targets, one per call of `Next`, until the team is found or the cycle
-- comes round to its first enemy again: each is a target change for every addon.
local function Look(how, tries, Next)
    local first
    Z.looking = how
    for _ = 1, tries do
        if Next() == false then break end
        local guid = UnitGUID("target")
        if not guid or guid == first then break end
        first = first or guid
        R.Sight("target", how)
        if Missing() == 0 then break end
    end
    Z.looking = nil
end
-- UnitXP's cycle looks as far as it is told (README ### Targeting: the range in yards,
-- else UXP_TargetFarRange, 41). Past the setting's 61 too: the v94 release notes give
-- "a large range, such as 1000" to keep the old unlimited reach.
local function Cycle() return UnitXP("target", "nextEnemyInCycle", REACH) and true or false end
-- GAP: the client gets no arenaN units; a DLL should give the opponents. UnitXP's
-- enemy cycle (README ### Targeting) moves your target, so it runs only while you have
-- none and a slot of the team has no GUID; after 20 s every third second.
local sweep, ticks, plates = nil, 0, {} -- plates: filled at each tick
local function Stop()
    if sweep then sweep:Cancel(); sweep = nil end
    Widen(false)
end
local function Sweep()
    if Z.over or Missing() == 0 then return Stop() end
    ticks = ticks + 1
    if (ticks % 5 == 1 or ticks > 55 and ticks < 70) and #list < Z.Size() then
        RequestArenaScoreInfo()
        R.AskScores()
    end
    for _, guid in ipairs(C_NamePlate.GetNamePlateGUIDs(plates)) do
        Named(guid, "plate")
        Creature(guid)
    end
    for _, e in ipairs(list) do R.Resolve(e) end
    A.Pets.Resolve()
    if ticks > 20 and ticks % 3 ~= 0 or UnitExists("target") then return end
    Look("cycle", 10, Cycle)
    -- Then the game's own Tab (### TargetNearestEnemy: players, pets and totems in
    -- front, then near you): a teammate tabbed to an enemy behind the gates that
    -- the cycle had not found (seen in play 2026-11-30). Its reach (cvar
    -- targetNearestDistance, 41 yards) is 80 for this look only, put back before
    -- your own Tab can use it. UNVERIFIED: that a cvar set and reset in one frame
    -- takes effect, and that the game takes 80; the match log says "via tab".
    local reach = Missing() > 0 and GetCVar("targetNearestDistance")
    if reach then
        SetCVar("targetNearestDistance", tostring(REACH))
        Look("tab", 5, TargetNearestEnemy)
        SetCVar("targetNearestDistance", reach)
    end
    ClearTarget()
end
local function Search()
    if sweep or Z.over or Missing() == 0 then return end
    sweep = C_Timer.NewTicker(1, Sweep)
    Widen(true)
end
-- A bigger team has more enemies to find: the slots, and the search again.
function Z.Group()
    A.Log("group", Ourselves())
    A.Rows.Dirty()
    Search()
end

-- AURA_CAST_ON_OTHER names the caster of every aura.
local combat = CreateFrame("Frame")
local ON = {
    AURA_CAST_ON_OTHER = function(spell, caster, target)
        Named(caster)
        Named(target)
        Creature(caster)
        T.Hid(caster, spell)
    end,
    SPELL_GO_OTHER = function(_, spell, caster, target)
        Named(caster)
        Named(target)
        Creature(caster)
        T.Hid(caster, spell)
        -- A hidden enemy's spell on one of you: where he is, and a card.
        -- UNVERIFIED: that the server sends a stealthed caster's spell to its target.
        local e = byGUID[caster]
        if e and (e.stealth or not e.visible) and target and A.Ours(target) then
            T.Spotted(e, target)
            A.Stealth.Ambush(e, spell, UnitName(target) or "?")
        end
    end,
    SPELL_DAMAGE_EVENT_OTHER = function(target, caster)
        Named(target)
        Named(caster)
    end,
    BUFF_ADDED_OTHER = function(guid, _, spell, _, _, _, change)
        Named(guid)
        if change == 0 then T.Hid(guid, spell) end -- newly on him (EVENTS.md, buff events)
    end,
    DEBUFF_ADDED_OTHER = function(guid) Named(guid) end,
    CHAT_MSG_ADDON = function(prefix, msg) if prefix == "TW_ARENA" then Scoreboard(msg) end end,
}
combat:SetScript("OnEvent", function(_, event, a1, a2, a3, a4, a5, a6, a7) ON[event](a1, a2, a3, a4, a5, a6, a7) end)

-- The last team you met (db.lastFoes): arena queues often pair two teams again
-- (the match logs, 2026-11-29: Believer, Brixxy and Qibby met three times; the
-- player, 2026-11-30: a teammate said "same team" while AutoArena showed
-- nothing). Their GUIDs are watched from the loading screen, so one of them
-- coming into view is found with no plate or event (### UNIT_VISIBILITY_CHANGED,
-- by GUID). Nothing of them shows until one is in view: no guessing (the player,
-- 2026-11-30: "I dont want ANY guessing to happen").
local last = CreateFrame("Frame")
last:SetScript("OnEvent", function(_, _, guid, visible)
    if visible then R.Sight(guid, "last match") end
end)
function Z.Remember()
    if #list == 0 then return end
    db.lastFoes = {}
    for i, e in ipairs(list) do db.lastFoes[i] = { name = e.name, class = e.class, guid = e.guid } end
end
local function Expect()
    local guids = {}
    for _, foe in ipairs(db.lastFoes) do guids[#guids + 1] = foe.guid end
    if #guids == 0 then return end
    last:RegisterGUIDEvent("UNIT_VISIBILITY_CHANGED", unpack(guids))
    for _, guid in ipairs(guids) do
        if UnitIsVisible(guid) then R.Sight(guid, "last match") end
    end
end

A.OnZone(function()
    local on = A.zone.arena
    match, size, most, ticks = nil, nil, 0, 0
    table.wipe(known)
    A.Pets.Reset()
    Stop()
    last:UnregisterGUIDEvent("UNIT_VISIBILITY_CHANGED")
    -- A match already over is the one just left: the loading screen out still reads
    -- the arena's name for half a second (the match log, 2026-11-29). Asking its scores
    -- then opened the game's score window, empty, in the open world
    -- (WorldStateFrame.lua:221, 354).
    Z.over = on and GetBattlefieldWinner() ~= nil
    for event in pairs(ON) do
        if on then combat:RegisterEvent(event) else combat:UnregisterEvent(event) end
    end
    if not on or Z.over then return end
    match = { start = GetTime(), zone = A.zone.name, group = Ourselves(), log = {} }
    table.insert(db.arenaLog, 1, match)
    for i = #db.arenaLog, 9, -1 do db.arenaLog[i] = nil end
    Expect()
    R.AskScores()
    RequestArenaScoreInfo()
    Search()
end)
