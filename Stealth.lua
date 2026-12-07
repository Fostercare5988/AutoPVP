-- AutoPVP stealth: the card that says who is hidden near you, the arena's ambush card
-- and drinking alert. One card for every place.
local _, A = ...
local C = {}
A.Stealth = C

-- The card stands while you see a hidden enemy and goes when you no longer do (the
-- player, 2026-11-27: "often I play with no sound or my attention is elsewhere... make
-- the popup go away if we cant see the enemy, and make it appear WHENEVER we see them").
-- Seeing is the game showing him to you: any distance, any wall (2026-12-02: "a user of
-- the addon does not need a limit"). With several, the newest seen is on the card and
-- the next takes his place when he goes. A click targets him. A hider newly seen takes
-- the card at once, over an ambush card too ("they get the card immediately and can
-- click it to target").
local card = A.Card("AutoPVP_StealthCard", -180)
-- The card shows the hiding spell's own icon; these when it is not known.
local ICON = { STEALTH = "Ability_Stealth", VANISH = "Ability_Vanish", PROWL = "Ability_Ambush",
    MELD = "Ability_Ambush", ["INVIS POT"] = "INV_Potion_25", CLOAK = "INV_Misc_Cape_18", INVIS = "INV_Potion_25" }
local seen, onCard = {}, nil
-- e: a hider seen. Outside arenas one rings once a minute, so a hider at the edge of
-- your sight does not ring at each step in and out of it (old AutoBG's rule).
local function Sound(e)
    if not A.zone.set.sounds then return end
    if e and not A.zone.arena then
        local now = GetTime()
        if e.rangAt and now - e.rangAt < 60 then return end
        e.rangAt = now
    end
    PlaySound("RaidWarning")
end
-- His yards on the card, written when the whole yard changes: the card's own look while
-- it stands (gap 1, Core.lua), so it needs no enemy frame.
local yards
local function Line(e)
    return A.Colored(e.name, e.class) .. " is stealthed " .. (yards and yards .. " yd away" or "nearby")
end
local function Measure()
    local d = A.Yards(onCard.guid, true)
    return d and math.floor(d + 0.5)
end
local function Look()
    local n = Measure()
    if n ~= yards then yards = n; card.line:SetText(Line(onCard)) end
end
local function Hold(e)
    if not A.zone.set.stealth then e = nil end -- the place's switch
    onCard = e
    A.WatchDistance("stealth", e and Look or nil)
    if not e then
        -- The sample stands until the preview ends, to be dragged.
        if not (A.previewing and A.here.stealth) then return card:Hide() end
        return card:Warn("|cffff4040STEALTH|r", "Thandril is stealthed 14 yd away", "Interface\\Icons\\Ability_Stealth", nil, nil, nil, true)
    end
    e.onCardAs, yards = e.stealth, Measure()
    local icon = e.stealthSpell and select(3, GetSpellInfo(e.stealthSpell))
    card:Warn("|cffff4040" .. e.stealth .. "|r", Line(e), icon or "Interface\\Icons\\" .. (ICON[e.stealth] or "Ability_Stealth"),
        e.name, e.guid, A.StripRealm(e.name) .. " is stealthed near me", true)
    -- Sap on click, a Rogue's choice (the player, 2026-11-27: off by default, as
    -- other classes cannot Sap): cast on his GUID, your target kept
    -- (### frame:SetAttribute, verb "spell", C_Spell.CastAtUnit).
    if A.zone.set.sapClick and select(2, UnitClass("player")) == "ROGUE" then
        card:SetAttribute("type1", "spell")
        card:SetAttribute("spell1", "Sap")
    end
end
card.after = function() if not onCard then Hold(seen[#seen]) end end
-- The preview, the place or the Sap switch changed. An ambush card runs its time.
A.OnPlace(function() if onCard or not card.timer then Hold(onCard or seen[#seen]) end end)

-- /autopvp sap: Sap on the enemy on the card, your target kept (the player,
-- 2026-11-27: "that very thing on a Keybind"); quiet with no card.
function C.Sap()
    if onCard then C_Spell.CastAtUnit("Sap", onCard.guid) end
end
-- One who hides in your view leaves it a moment later unless you see through his
-- stealth (Track.lua's hidAt): the card waits that moment, or every hider in sight
-- flashed it with its sound (the player, 2026-12-06: "In AV I get the Stealth Card
-- popup+sound very often and I am NOT seeing anybody"). UNVERIFIED: that the server
-- takes him out of view within half a second; the arena log has each "out of view".
local WAIT = 0.5
-- Called on every change of an enemy's stealth, view or death (Track.lua's Draw).
function C.Detect(e)
    local on = e.stealth and e.visible and not e.dead and true or nil
    local wait = on and e.hidAt and e.hidAt + WAIT - GetTime()
    if wait and wait > 0 then
        e.recheck = e.recheck or function() e.waiting = nil; C.Detect(e) end
        if not e.waiting then e.waiting = C_Timer.NewTimer(wait, e.recheck) end
        on = nil
    end
    if on == e.detected then
        if on and onCard == e and e.onCardAs ~= e.stealth then Hold(e) end -- Stealth became Vanish
        return
    end
    e.detected = on
    if on then
        seen[#seen + 1] = e
        Hold(e)
        if onCard then -- not with its switch off
            A.Log("card", e.name .. " " .. e.stealth)
            Sound(e)
        end
    else
        for i = #seen, 1, -1 do
            if seen[i] == e then
                for j = i, #seen do seen[j] = seen[j + 1] end
            end
        end
        if onCard == e then Hold(seen[#seen]) end
    end
end
-- An enemy who leaves the list leaves the card.
function C.Undetect(e)
    e.stealth = nil
    C.Detect(e)
end

-- An arena's hidden enemy casts on you or your group (a Sap, an opener): a card for
-- 4.5 s, then the stealth card again if you still see one. 3 s between two of one enemy.
function C.Ambush(e, spell, target)
    if not A.zone.set.stealth then return end
    local now = GetTime()
    if e.ambushAt and now - e.ambushAt < 3 then return end
    e.ambushAt = now
    local name, _, icon = GetSpellInfo(spell)
    name = name or "Ambush"
    onCard = nil
    A.WatchDistance("stealth", nil)
    card:Warn("|cffff4040" .. name .. "|r", A.Colored(e.name, e.class) .. " on " .. A.StripRealm(target),
        icon, e.name, e.guid, A.StripRealm(e.name) .. ": " .. name .. " on " .. A.StripRealm(target))
    Sound()
end
-- A drink in sight, once per enemy each 10 s. Everyone drinks behind the gates:
-- the alert waits until he can be attacked. UNVERIFIED: that the other team is
-- not attackable before the start.
function C.Drink(e, aura)
    if not A.zone.set.drink then return end
    if not (aura.name and string.find(aura.name, "Drink", 1, true) and UnitCanAttack("player", e.guid)) then return end
    if e.drankAt and GetTime() - e.drankAt < 10 then return end
    e.drankAt = GetTime()
    UIErrorsFrame:AddMessage(A.StripRealm(e.name) .. " is drinking", 0.4, 0.75, 1)
    Sound()
end
