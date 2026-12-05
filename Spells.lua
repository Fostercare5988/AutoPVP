-- AutoPVP spells, arenas only: what holds each enemy (crowd control or immunity, on his
-- row), how much shorter the next hold of its kind will be (diminishing returns),
-- and his big cooldowns. Every number is the client's own spell data, which the
-- server's patches set: no spell table to keep up to date.
--   ### C_Spell.GetSpellMechanicByID: a spell's mechanic (the ID table there).
--   NamPower GetSpellRecField: "effectMechanic", "recoveryTime", "categoryRecoveryTime".
--   ### C_UnitAuras (Caster & timing): an aura's duration and expirationTime on
--   another unit come from the cast the client saw, without diminishing returns.
local _, A = ...
local db = A.db
local S = {}
A.Spells = S

-- Mechanics by ID (### C_Spell.GetSpellMechanicByID's table): how strong the hold
-- is (the strongest shows), and its diminishing-returns group. OctoWoW publishes
-- no rules: the groups of MaNGOS cores (polymorph, sap and gouge share one),
-- halved each time, immune after the third, 15 s after the last one ends, are
-- measured in play (below) and shown only once proven: no guessing (the player,
-- 2026-11-30: "I dont want ANY guessing to happen").
local HOLD = {
    [25] = { 6 },                    -- invulnerable: Divine Shield, Ice Block
    [18] = { 5, "banish" }, [1] = { 5, "charm" },
    [17] = { 5, "incap" }, [14] = { 5, "incap" }, [12] = { 5, "stun" },
    [5] = { 5, "fear" }, [22] = { 5, "fear" }, [24] = { 5, "horror" },
    [2] = { 5, "disorient" }, [10] = { 5, "sleep" }, [20] = { 5, "shackle" },
    [9] = { 3, "silence" }, [3] = { 2, "disarm" }, [7] = { 1, "root" }, [13] = { 1, "root" },
}
local INTERRUPT = 26 -- MECHANIC_INTERRUPT (vmangos SpellDefines.h). UNVERIFIED that Kick, Pummel, Counterspell, Earth Shock carry it.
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

-- What the play taught about a group (db.dr[group] = { agreed, disagreed }): a
-- hold that ran the shortened time agrees, one that outlasted it disagrees.
-- Two agreements and none against: known. Two against and none for: the group
-- has no diminishing returns here. Else unproven: measured, never shown.
local function Rule(group)
    local t = db.dr[group]
    local yes, no = t and t[1] or 0, t and t[2] or 0
    if no >= 2 and yes == 0 then return "none" end
    if yes >= 2 and no == 0 then return "known" end
    return "unproven"
end
local function Learn(e, h, now)
    if not (h.full and h.level and h.level >= 2) then return end
    local ran, expect = now - h.from, h.full * (FACTOR[h.level] or 0)
    local t = db.dr[h.group] or { 0, 0 }
    db.dr[h.group] = t
    if ran > expect + 1 then t[2] = t[2] + 1
    elseif math.abs(ran - expect) <= 0.7 then t[1] = t[1] + 1 end
    A.Log("dr", string.format("%s %s %d: %.1f of %.1f s", e.name, h.group, h.level, ran, h.full))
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

-- An aura on him (Track.lua). seen: up when he came into view, so its start
-- is not known and it counts for no diminishing returns.
function S.Aura(e, a, seen)
    local kind = HoldOf(a.spellId)
    if not kind then return end
    local now = GetTime()
    e.holds = e.holds or {}
    local h = { spell = a.spellId, rank = kind[1], group = kind[2], from = now }
    local full = a.duration and a.duration > 0 and a.duration or nil
    if kind[2] and not seen then
        e.dr = e.dr or {}
        local st = e.dr[kind[2]] or { level = 0, active = 0 }
        e.dr[kind[2]] = st
        st.level = (st.active > 0 or st.resetAt and now < st.resetAt) and st.level + 1 or 1
        st.active, st.resetAt, st.spell = st.active + 1, nil, a.spellId
        h.level, h.full = st.level, full
        if st.wake then st.wake:Cancel(); st.wake = nil end
    end
    local factor = h.level and Rule(h.group) == "known" and FACTOR[h.level] or 1
    h.to = seen and a.expirationTime and a.expirationTime > 0 and a.expirationTime
        or full and now + full * factor or nil
    e.holds[a.auraInstanceID] = h
    Top(e)
    Draw(e)
end
-- An aura gone from him: its hold ends, and its group's window starts.
function S.Removed(e, id)
    local h = e.holds and e.holds[id]
    if not h then return end
    e.holds[id] = nil
    local now = GetTime()
    local st = h.level and e.dr and e.dr[h.group]
    if st then
        st.active = math.max(0, st.active - 1)
        if st.active == 0 then
            st.resetAt = now + RESET
            if st.wake then st.wake:Cancel() end
            st.wake = C_Timer.NewTimer(RESET, function() st.wake = nil; Draw(e) end)
        end
        Learn(e, h, now)
    end
    Top(e)
    Draw(e)
end
-- Coming into view, dead or a new match: what was held is read again.
function S.Clear(e)
    if e.holds then table.wipe(e.holds) end
    e.hold = nil
end
local EMPTY = {}
function S.Reset(e)
    S.Clear(e)
    for _, st in pairs(e.dr or EMPTY) do if st.wake then st.wake:Cancel() end end
    e.dr = nil
    if e.cdWake then e.cdWake:Cancel(); e.cdWake = nil end
    e.cds = nil
end

-- The proven groups to show, newest first (out[i] = st), and each one's label.
-- Asked at every redraw of a row: no table or function is made.
local LABEL = {}
for n = 1, 3 do LABEL[n] = NEXT_COLOR[n] .. NEXT[n] .. "|r" end
function S.Label(st) return LABEL[math.min(st.level, 3)] end
local function Newest(a, b) return (a.resetAt or 1e9) > (b.resetAt or 1e9) end
function S.Groups(e, out)
    for i = #out, 1, -1 do out[i] = nil end
    local now = GetTime()
    for group, st in pairs(e.dr or EMPTY) do
        if st.level > 0 and (st.active > 0 or st.resetAt and now < st.resetAt) and (e.sample or Rule(group) == "known") then
            out[#out + 1] = st
            st.group = group
        end
    end
    if #out > 1 then table.sort(out, Newest) end
    return out
end

-- His spell cast (Track.lua): a big cooldown starts. e.cds, newest first;
-- kept in order by hand (table.remove stops shrinking a table on Lua 5.0, Track.lua).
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
    local secs = CooldownOf(spell)
    if secs == 0 then return end
    e.cds = e.cds or {}
    Drop(e.cds, spell)
    for i = #e.cds, 1, -1 do e.cds[i + 1] = e.cds[i] end
    e.cds[1] = { spell = spell, at = GetTime(), secs = secs }
    if e.cdWake then e.cdWake:Cancel() end
    Expire(e)
end
