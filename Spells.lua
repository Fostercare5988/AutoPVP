-- AutoPVP spells, arenas only: what holds each enemy (crowd control, on his row), how
-- much shorter the next hold of its kind will be (diminishing returns), his big
-- defensives and his big cooldowns. Every number is the client's own spell data, which
-- the server's patches set: no spell table to keep up to date.
--   ### C_Spell.GetSpellMechanicByID: a spell's mechanic (the ID table there).
--   NamPower GetSpellRecField: "effectMechanic", "recoveryTime", "categoryRecoveryTime".
--   ### C_UnitAuras (Caster & timing): an aura's duration and expirationTime on
--   another unit come from the cast the client saw, without diminishing returns.
local _, A = ...
local db = A.db
local S = {}
A.Spells = S

-- Mechanics by ID (### C_Spell.GetSpellMechanicByID's table): how strong the hold
-- is (the strongest shows), and its group: the holds that may share diminishing
-- returns. Which do is learned in play (below) and shown only once proven: no
-- guessing (the player, 2026-11-30: "I dont want ANY guessing to happen"). Only a
-- debuff holds him: his own buffs carry mechanics too (octowow.st/db, 2026-12-07: Ice
-- Block is "frozen", as Freezing Trap is; Divine Shield and Blessing of Protection
-- "invulnerable"), and they are his defensives (below). Every class's holds read in
-- OctoWoW's Spell.dbc, 2026-12-16: each carries its mechanic, and "frozen" (13) is
-- Freezing Trap, a stun.
local HOLD = {
    [18] = { 5, "banish" }, [1] = { 5, "charm" },
    [17] = { 5, "incap" }, [14] = { 5, "incap" }, [12] = { 5, "stun" },
    [5] = { 5, "fear" }, [22] = { 5, "fear" }, [24] = { 5, "horror" },
    [2] = { 5, "disorient" }, [10] = { 5, "sleep" }, [20] = { 5, "shackle" },
    [13] = { 5, "freeze" }, [9] = { 3, "silence" }, [3] = { 2, "disarm" }, [7] = { 1, "root" },
}
local INTERRUPT = 26 -- MECHANIC_INTERRUPT (vmangos SpellDefines.h): Kick, Pummel, Shield Bash, Counterspell, Earth Shock, Spell Lock
local FACTOR = { 1, 0.5, 0.25 }
local RESET = 15
local NEXT = { "½", "¼", "IMM" }
local NEXT_COLOR = { "|cff59ff72", "|cffffd100", "|cffff4040" }

-- A spell's mechanics: its own, then its effects' (a stun on the second effect).
local holdOf, cdOf, mech = {}, {}, {}
local function Mechanics(spell)
    for i = #mech, 1, -1 do mech[i] = nil end
    local m = C_Spell.GetSpellMechanicByID(spell)
    if m and m > 0 then mech[1] = m end
    local fx = GetSpellRecField(spell, "effectMechanic")
    for i = 1, 3 do
        if fx and fx[i] and fx[i] > 0 then mech[#mech + 1] = fx[i] end
    end
    return mech
end
local function HoldOf(spell)
    if holdOf[spell] == nil then
        local best = false
        for _, m in ipairs(Mechanics(spell)) do
            local h = HOLD[m]
            if h and (not best or h[1] > best[1]) then best = h end
        end
        holdOf[spell] = best
    end
    return holdOf[spell]
end
-- A cooldown worth a slot: 15 s or more, or an interrupt (any length). 0: none.
local function CooldownOf(spell)
    if not cdOf[spell] then
        local secs = math.max(GetSpellRecField(spell, "recoveryTime") or 0,
            GetSpellRecField(spell, "categoryRecoveryTime") or 0) / 1000
        local kick = false
        for _, m in ipairs(Mechanics(spell)) do kick = kick or m == INTERRUPT end
        cdOf[spell] = (secs >= 15 or kick and secs > 0) and secs or 0
    end
    return cdOf[spell]
end

-- Which holds share diminishing returns, by spell name (ranks are one): two spells of
-- a group share them or not, and a spell shares with itself unless it has none. Each
-- pair is learned in play (db.shares["A|B"] = { agree, disagree }): a hold after one
-- it may share with ran the shortened time (agree) or outlasted it by a second
-- (disagree), by the MaNGOS cores' rule each vote tests: halved each time, immune
-- after the third, 15 s after the newest of a chain ends. Two agreements and none
-- against: shared; two against and none for: not shared; else unproven, measured and
-- never shown. One kind per mechanic could never be proven: in the 2026-12 match
-- logs a stun after a stun ran its full 5 s, other stuns half.
local keys = {} -- each pair's key, made once
local function Key(a, b)
    if a > b then a, b = b, a end
    local row = keys[a] or {}
    keys[a] = row
    if not row[b] then row[b] = a .. "|" .. b end
    return row[b]
end
local function Share(a, b)
    local t = db.shares[Key(a, b)]
    local yes, no = t and t[1] or 0, t and t[2] or 0
    if yes >= 2 and no == 0 then return true end
    if no >= 2 and yes == 0 then return false end
end
-- His recent holds of a group, oldest first: holding him, or ended under 15 s ago.
-- Kept in order by hand (KNOWN_PATTERNS KP-65).
local function Trim(list, now)
    local n = 0
    for i = 1, #list do
        local h = list[i]
        list[i] = nil
        if not (h.ended and h.ended + RESET <= now) then n = n + 1; list[n] = h end
    end
end
-- A new hold's place: after the newest recent hold proven to share with it (that
-- one's level + 1), else first. One recent hold of an unproven pair and no proven
-- chain: the hold tests that pair, with no level shown. Anything more: no level.
local function Chain(h, list)
    local best, test, unsure
    for _, o in ipairs(list) do
        local s = Share(o.name, h.name)
        if s then
            if not o.level then unsure = true elseif not best or o.level > best.level then best = o end
        elseif s == nil then
            unsure = unsure or test ~= nil
            test = o
        end
    end
    if unsure then return end
    if not test then
        h.prev, h.level = best, best and best.level + 1 or 1
        if h.level > 3 then h.prev, h.level = nil, nil end
    elseif not best and test.level and test.level < 3 then
        h.test = test
    end
end
-- At a hold's end its run votes on the pair it tested or chained from. Not when his
-- trinket or a racial ended it, nor a hold so short that run whole it reads shortened.
local function Vote(e, h, now)
    local other = h.prev or h.test
    if not (other and h.full) or h.lost then return end
    if e.trinketAt and now - e.trinketAt < 1 or e.racialAt and now - e.racialAt < 1 then return end
    local level = h.level or other.level + 1
    local ran, expect = now - h.from, h.full * FACTOR[level]
    if h.full - expect < 1.5 then return end
    local t = db.shares[Key(other.name, h.name)] or { 0, 0 }
    db.shares[Key(other.name, h.name)] = t
    if ran > expect + 1 then t[2] = t[2] + 1
    elseif math.abs(ran - expect) <= 0.7 then t[1] = t[1] + 1 end
    A.Log("dr", string.format("%s %s (%d) after %s (%d) %d: %.1f of %.1f s", e.name, h.name, h.spell,
        other.name, other.spell, level, ran, h.full))
end

-- The strongest hold on him is the one his row shows (e.hold).
local function Top(e)
    local best
    for _, h in pairs(e.holds) do
        if not best or h.rank > best.rank or h.rank == best.rank and (h.to or 0) > (best.to or 0) then best = h end
    end
    e.hold = best
end
local function Draw(e) A.Rows.Row(e) end
-- A hold's end: its chain's window is open 15 s more, then its icon goes.
local function End(e, h, now)
    h.ended = now
    h.wake = C_Timer.NewTimer(RESET, function() h.wake = nil; Draw(e) end)
end
local EMPTY = {}

-- His big defensives, from what each buff does (### C_Spell.GetSpellEffectInfo): immune
-- to physical damage or to all magic, 20% or less damage taken, or 25% more dodge or
-- parry, for a minute at most (NamPower GetSpellDuration). Aura codes (vmangos
-- SpellAuraDefines.h, which NamPower's EVENTS.md links): 39 SCHOOL_IMMUNITY and 40
-- DAMAGE_IMMUNITY (a school mask: 1 physical, 126 all magic), 87
-- MOD_DAMAGE_PERCENT_TAKEN, 49 MOD_DODGE_PERCENT, 47 MOD_PARRY_PERCENT. octowow.st/db,
-- 2026-12-07: Ice Block 11958, Divine Shield 642 and 1020, Divine Protection 498 and
-- 5573 immune to 1 and 126; Blessing of Protection 1022, 5599, 10278 and the
-- Invulnerability potion 3169 to 1; Evasion 5277 dodge 50; Deterrence 19263 dodge and
-- parry 25; Shield Wall 871 damage taken -75. Not there: Barkskin 22812 and Last Stand
-- 12976 cut no damage, Elune's Grace 2651 is dodge 10, Fear Ward 6346 lasts 10 min.
-- An immunity shows over a cut, a cut over dodging.
local guardOf = {}
local function GuardOf(spell)
    if guardOf[spell] == nil then
        local best, ms = false, GetSpellDuration(spell, 1) or 0
        if ms > 0 and ms <= 60000 then
            for _, fx in ipairs(C_Spell.GetSpellEffectInfo(spell) or EMPTY) do
                local n, mask, rank = fx.basePoints + fx.baseDice, fx.miscValue, nil
                if (fx.auraName == 39 or fx.auraName == 40) and (mask % 2 == 1 or math.floor(mask / 2) % 64 == 63) then
                    rank = 3
                elseif fx.auraName == 87 and n <= -20 then
                    rank = 2
                elseif (fx.auraName == 49 or fx.auraName == 47) and n >= 25 then
                    rank = 1
                end
                if rank and rank > (best or 0) then best = rank end
            end
        end
        guardOf[spell] = best
    end
    return guardOf[spell]
end
-- The strongest shows (e.guard); one whose time ran out while he was out of view
-- goes at its end, as no aura event comes then.
local function TopGuard(e)
    local now, best, soonest = GetTime(), nil, nil
    for id, g in pairs(e.guards) do
        if g.to and g.to <= now then
            e.guards[id] = nil
        else
            if not best or g.rank > best.rank or g.rank == best.rank and (g.to or 1e9) > (best.to or 1e9) then best = g end
            if g.to and (not soonest or g.to < soonest) then soonest = g.to end
        end
    end
    e.guard = best
    if e.guardWake then e.guardWake:Cancel(); e.guardWake = nil end
    if soonest then
        e.guardEnd = e.guardEnd or function() e.guardWake = nil; TopGuard(e); Draw(e) end
        e.guardWake = C_Timer.NewTimer(soonest - now, e.guardEnd)
    end
end
-- A buff on him. One already up when he came into view, its cast unseen (no caster:
-- ### C_UnitAuras, Caster & timing), shows no time: when it started is not known.
local function Guard(e, a, seen)
    local s = A.zone.set
    if not (s.show and s.defensives) then return end -- the switch stops its work
    local rank = GuardOf(a.spellId)
    if not rank then return end
    local now, full = GetTime(), a.duration and a.duration > 0 and a.duration or nil
    local to = a.expirationTime and a.expirationTime > 0 and (not seen or a.sourceGUID) and a.expirationTime
        or not seen and full and now + full or nil
    e.guards = e.guards or {}
    e.guards[a.auraInstanceID] = { spell = a.spellId, rank = rank, from = to and full and to - full or now, to = to }
    TopGuard(e)
    Draw(e)
end

-- An aura on him (Track.lua). seen: up when he came into view, so its start
-- is not known and it counts for no diminishing returns.
function S.Aura(e, a, seen)
    if a.isHelpful then return Guard(e, a, seen) end
    local kind = HoldOf(a.spellId)
    if not kind then return end
    local now = GetTime()
    e.holds = e.holds or {}
    local h = { spell = a.spellId, name = a.name or GetSpellInfo(a.spellId) or "", rank = kind[1], group = kind[2], from = now }
    local full = a.duration and a.duration > 0 and a.duration or nil
    if kind[2] and not seen then
        e.recent = e.recent or {}
        local list = e.recent[kind[2]] or {}
        e.recent[kind[2]] = list
        Trim(list, now)
        Chain(h, list)
        h.full, h.listed = full, true
        list[#list + 1] = h
    end
    h.to = seen and a.expirationTime and a.expirationTime > 0 and a.expirationTime
        or full and now + full * (h.level and FACTOR[h.level] or 1) or nil
    e.holds[a.auraInstanceID] = h
    Top(e)
    Draw(e)
end
-- An aura gone from him: its hold ends and votes; a defensive just goes.
function S.Removed(e, id)
    if e.guards and e.guards[id] then
        e.guards[id] = nil
        TopGuard(e)
        return Draw(e)
    end
    local h = e.holds and e.holds[id]
    if not h then return end
    e.holds[id] = nil
    local now = GetTime()
    if h.listed then
        End(e, h, now)
        Vote(e, h, now)
    end
    Top(e)
    Draw(e)
end
-- Coming into view or dead: what holds him is read again. A hold lost so ends for
-- its chain now, and votes nothing.
function S.Clear(e)
    local now = GetTime()
    for _, h in pairs(e.holds or EMPTY) do
        if h.listed and not h.ended then h.lost = true; End(e, h, now) end
    end
    if e.holds then table.wipe(e.holds) end
    e.hold = nil
    if e.guards then table.wipe(e.guards); TopGuard(e) end
end
function S.Reset(e)
    S.Clear(e)
    for _, list in pairs(e.recent or EMPTY) do
        for _, h in ipairs(list) do if h.wake then h.wake:Cancel(); h.wake = nil end end
    end
    e.recent = nil
    if e.cdWake then e.cdWake:Cancel(); e.cdWake = nil end
    e.cds = nil
end

-- The chains whose next hold's length is proven, newest first (out[i] = the chain's
-- newest hold, its spell and level): the spell proven to share with itself, and no
-- recent hold of its group unproven with it. Asked at every redraw of a row: no table
-- or function is made.
local LABEL = {}
for n = 1, 3 do LABEL[n] = NEXT_COLOR[n] .. NEXT[n] .. "|r" end
function S.Label(h) return LABEL[math.min(h.level, 3)] end
local function Proven(list, h, i)
    if not h.level or Share(h.name, h.name) ~= true then return false end
    for j = 1, #list do
        local s = j ~= i and Share(list[j].name, h.name)
        if s == nil or s and j > i then return false end -- unproven, or a newer one of its chain
    end
    return true
end
local function Newest(a, b) return a.from > b.from end
function S.Groups(e, out)
    for i = #out, 1, -1 do out[i] = nil end
    local now = GetTime()
    for _, list in pairs(e.recent or EMPTY) do
        if not e.sample then Trim(list, now) end
        for i = 1, #list do
            local h = list[i]
            if h.level and (e.sample or Proven(list, h, i)) then out[#out + 1] = h end
        end
    end
    if #out > 1 then table.sort(out, Newest) end
    return out
end

-- His spell cast (Track.lua): a big cooldown starts. e.cds, newest first;
-- kept in order by hand (KNOWN_PATTERNS KP-65).
-- Drop takes out the spell cast again, or with `now` every cooldown over by then.
local function Drop(cds, spell, now)
    local n = 0
    for i = 1, #cds do
        local c = cds[i]
        cds[i] = nil
        if c.spell ~= spell and not (now and c.at + c.secs <= now) then n = n + 1; cds[n] = c end
    end
end
local function Expire(e)
    e.cdWake = nil
    local now, soonest = GetTime(), nil
    Drop(e.cds, nil, now)
    for _, c in ipairs(e.cds) do
        if not soonest or c.at + c.secs < soonest then soonest = c.at + c.secs end
    end
    if soonest then
        e.cdExpire = e.cdExpire or function() Expire(e) end
        e.cdWake = C_Timer.NewTimer(soonest - now, e.cdExpire)
    end
    Draw(e)
end
function S.Cast(e, spell)
    if not (A.zone.set.show and A.zone.set.cooldowns) then return end -- the lane's switch
    local secs = CooldownOf(spell)
    if secs == 0 then return end
    e.cds = e.cds or {}
    Drop(e.cds, spell)
    for i = #e.cds, 1, -1 do e.cds[i + 1] = e.cds[i] end
    e.cds[1] = { spell = spell, at = GetTime(), secs = secs }
    if e.cdWake then e.cdWake:Cancel() end
    Expire(e)
end
