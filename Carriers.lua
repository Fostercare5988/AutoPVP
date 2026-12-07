-- AutoPVP carriers: both Warsong Gulch flag carriers, from the server's lines
-- (KNOWN_PATTERNS KP-37: "The Horde flag was picked up by X!" makes X a carrier
-- for the Alliance), then followed by GUID (### frame:RegisterGUIDEvent).
local _, A = ...
local C = {}
A.Carriers = C
local carrier = {} -- side -> { name, guid }
local cards = {}
local frame = CreateFrame("Frame")
local EVENTS = { "UNIT_HEALTH", "UNIT_AURA_DELTA", "UNIT_VISIBILITY_CHANGED" }
local ASSAULT = { "Focused Assault", "Brutal Assault" } -- the stacking debuffs on a carrier

-- A card: the old black see-through card, more see-through, the bar in the
-- side's colour (the player, 2026-11-27: the rounded class-colour card "looks
-- like crap", both were blue). The flag he holds, a white name and his health,
-- the Assault stacks and the yards, big and bold.
local W, H = 180, 30
-- The flag each side's carrier holds, as the client's map names it (FrameXML
-- WorldMapFrame.lua:619) and as its replay bar draws it (OctoReplayBar.lua:94). The
-- Alliance's carrier holds the Horde flag (KP-37).
local HOLDS = { Alliance = "HordeFlag", Horde = "AllianceFlag" }
local function Card(side, x)
    local c = CreateFrame("Button", "AutoPVP_" .. side .. "Carrier", UIParent)
    c:SetWidth(W)
    c:SetHeight(H)
    A.Movable(c, "TOP", x, -120)
    A.UnitButton(c)
    A.Surface(c, 0.45)
    c.health = CreateFrame("StatusBar", nil, c)
    c.health:SetStatusBarTexture(A.GLOSS)
    c.health:SetPoint("TOPLEFT", c, "TOPLEFT", 1, -1)
    c.health:SetPoint("BOTTOMRIGHT", c, "BOTTOMRIGHT", -1, 1)
    c.health:SetMinMaxValues(0, 1)
    local color = A.COLORS[side]
    -- See-through as the game's own skill bars are (FrameXML Blizzard_CraftUI.lua:184).
    c.health:SetStatusBarColor(color[1], color[2], color[3], 0.5)
    c.flag = c.health:CreateTexture(nil, "OVERLAY")
    c.flag:SetTexture("Interface\\WorldStateFrame\\" .. HOLDS[side])
    -- Big, so the side reads at a glance (the player, 2026-11-27: two shamans).
    c.flag:SetWidth(26)
    c.flag:SetHeight(26)
    c.flag:SetPoint("LEFT", c, "LEFT", 2, 0)
    c.name = A.Text(c.health, 13)
    c.name:SetPoint("LEFT", c.flag, "RIGHT", 2, 0)
    c.pct = A.Text(c.health, 12)
    c.pct:SetPoint("LEFT", c.name, "RIGHT", 5, 0)
    c.yards = A.Text(c.health, 15, true)
    c.yards:SetPoint("RIGHT", c, "RIGHT", -4, 0)
    c.stacks = A.Text(c.health, 12)
    c.stacks:SetPoint("RIGHT", c.yards, "LEFT", -5, 0)
    c.stacks:SetTextColor(1, 0.47, 0.2)
    c:SetScript("OnClick", function() A.Select(c.who, nil, GetMouseButtonClicked()) end)
    c:Hide()
    cards[side] = c
    return c
end
Card("Alliance", -100)
Card("Horde", 100)

local function Health(c, guid)
    local hp, max = guid and UnitHealth(guid) or 0, guid and UnitHealthMax(guid) or 0
    c.health:SetValue(max > 0 and hp / max or 1)
    c.pct:SetText(max > 0 and A.PCT[math.floor(hp / max * 100 + 0.5)] or "")
end
-- GAP: where a carrier out of view is. The server sends both carriers' places for the
-- map (UIParent.xml:23 asks each frame, WorldMapFrame.lua:608 draws them) as shares of
-- the map you are on, which is your zone's while it is closed (### The closed world map
-- follows the player's zone); ### C_Map.GetMapWorldSize makes yards of them. A DLL
-- should give C_PvP.GetBattlefieldFlagPosition(i, uiMapID) and the carrier's GUID.
-- UNVERIFIED: that the client names each flag by the side its carrier plays on, also
-- on a cross-faction team. So play proves it before a yard of it shows: while a carrier
-- is in view, his own yards check the map's, one look each 2 s (AutoPVPDB.carrierMap =
-- { agree, disagree }), and the map's yards show once 5 agree and under a tenth disagree.
local proof, checked = A.db.carrierMap, 0
local function MapYards(side)
    local px, py = GetPlayerMapPosition("player")
    local w, h = C_Map.GetMapWorldSize()
    if not (w and h and px and (px ~= 0 or py ~= 0)) then return end
    for i = 1, GetNumBattlefieldFlagPositions() do
        local x, y, token = GetBattlefieldFlagPosition(i)
        if token == HOLDS[side] and (x ~= 0 or y ~= 0) then
            local dx, dy = (x - px) * w, (y - py) * h
            return math.sqrt(dx * dx + dy * dy)
        end
    end
end
local function Proven()
    local agree = proof[1] or 0
    return agree >= 5 and (proof[2] or 0) * 10 < agree
end
-- A carrier in view at `y` yards: the map's place of his flag agrees within 20 yards
-- (the map's place can be a second old: 7 yards a second at a run), or is off by 50.
local function Check(side, y)
    local now = GetTime()
    if now - checked < 2 then return end
    local m = MapYards(side)
    if not m then return end
    checked = now
    local off = math.abs(m - y)
    if off <= 20 then proof[1] = (proof[1] or 0) + 1 elseif off > 50 then proof[2] = (proof[2] or 0) + 1 end
end
-- His yards: in view his own; out of view one of your group's from the last place
-- the server sent (### UnitDistanceSquared(unit)), any carrier's from the map once
-- proven.
local function Yards(side, k)
    local y = k.guid and A.Yards(k.guid, k.visible)
    if not (y or k.visible) and Proven() then y = MapYards(side) end
    return y
end
local STACKS, buf = {}, {} -- buf: one aura table, filled at each read
local function Info(side, yards)
    local c, k = cards[side], carrier[side]
    local n = k.stacks or 0
    if n > 0 and not STACKS[n] then STACKS[n] = n .. "x" end
    c.stacks:SetText(STACKS[n] or "")
    c.yards:SetText(A.YardText(yards, k.blocked))
end
local function Stacks(k)
    k.stacks = 0
    for _, name in ipairs(ASSAULT) do
        local aura = k.guid and C_UnitAuras.GetAuraDataBySpellName(k.guid, name, "HARMFUL", buf)
        if aura then k.stacks = aura.applications end
    end
end
local function Draw(side)
    local c, k = cards[side], carrier[side]
    if A.previewing then
        c.name:SetText(side == "Horde" and "Gruktar" or "Brightblade")
        c.health:SetValue(0.7)
        c.pct:SetText(A.PCT[70])
        c.stacks:SetText("3x")
        c.yards:SetText(A.YardText(side == "Horde" and 24 or 171))
        return c:SetShown(A.here.carriers or false)
    end
    if not k then
        A.Bind(c, nil)
        return c:Hide()
    end
    if not A.here.carriers then return c:Hide() end
    local guid = k.guid
    c.name:SetText(A.StripRealm(k.name))
    Health(c, guid)
    Info(side, Yards(side, k))
    c.who = k.name
    A.Bind(c, guid)
    c:Show()
end

-- Ten times a second: drawn again only when the yard or the line of sight changes.
-- A carrier out of view is grey: no line of sight to read. k.visible follows
-- UNIT_VISIBILITY_CHANGED: the look asks nothing of the view.
local function Look()
    for side, k in pairs(carrier) do
        local y = k.guid and A.Yards(k.guid, k.visible)
        if y and k.visible then Check(side, y) end
        if not (y or k.visible) and Proven() then y = MapYards(side) end
        if k.visible or y or k.yards then -- k.yards: the last drawn, gone when the map loses him
            local n = y and math.floor(y + 0.5)
            if not k.visible then k.blocked, k.away = true, true
            elseif k.away or A.lookTick % 5 == 0 or k.blocked == nil then k.blocked, k.away = A.Blocked(k.guid), nil end
            if n ~= k.yards or k.blocked ~= k.drawnBlocked then
                k.yards, k.drawnBlocked = n, k.blocked
                Info(side, y)
            end
        end
    end
end
local list = {}
local function Follow()
    for i = #list, 1, -1 do list[i] = nil end
    local seen = false
    for _, k in pairs(carrier) do
        if k.guid then
            list[#list + 1] = k.guid
            seen = seen or k.visible or A.InGroup(k.name)
        end
        seen = seen or Proven()
    end
    for _, e in ipairs(EVENTS) do
        if #list > 0 then frame:RegisterGUIDEvent(e, unpack(list)) else frame:UnregisterGUIDEvent(e) end
    end
    A.WatchDistance("carriers", seen and A.zone.set.carriers and Look or nil)
end
local Clear
frame:SetScript("OnEvent", function(_, event, guid, info)
    for side, k in pairs(carrier) do
        if k.guid == guid then
            local removed = event == "UNIT_AURA_DELTA" and k.aura and info and info.removedAuraInstanceIDs
            for i = 1, removed and #removed or 0 do
                if removed[i] == k.aura then return Clear(side) end
            end
            if event == "UNIT_HEALTH" then Health(cards[side], guid)
            elseif event == "UNIT_AURA_DELTA" then Stacks(k); Info(side, Yards(side, k))
            else k.visible = info and true or nil; Draw(side) end
        end
    end
    if event == "UNIT_VISIBILITY_CHANGED" then Follow() end
end)

local function Set(side, name, guid)
    name = string.gsub(name, "^%s*(.-)%s*$", "%1")
    A.NoteSide(name, side)
    local token = not guid and A.Token(name)
    local k = { name = name, guid = guid or token and UnitGUID(token) }
    -- In view now; from here on UNIT_VISIBILITY_CHANGED says.
    k.visible = k.guid and UnitIsVisible(k.guid) and true or nil
    carrier[side] = k
    Stacks(k)
    Follow()
    Draw(side)
end
Clear = function(side)
    carrier[side] = nil
    Follow()
    Draw(side)
end

-- The flag a carrier wears (octowow.st/db, 2026-11-23): 23333 Warsong Flag is
-- the Horde flag, so its carrier plays for the Alliance; 23335 Silverwing Flag
-- the Alliance flag. It names a carrier the lines never did (you came in after
-- the pickup): one of your group at once, an enemy once a token shows him.
local FLAG_AURA = { [23333] = "Alliance", [23335] = "Horde" }
function C.Aura(name, guid, spellId, instance)
    local side = FLAG_AURA[spellId]
    if not (side and name and A.zone.match == "Warsong Gulch") then return end
    local k = carrier[side]
    if not (k and k.name == name and k.guid == guid) then Set(side, name, guid) end
    carrier[side].aura = instance
end
local group, slots = CreateFrame("Frame"), {}
local function Scan(unit)
    if not UnitExists(unit) then return end
    C_UnitAuras.GetAuraSlots(unit, "HELPFUL", nil, nil, slots)
    for i = 1, slots.n do
        local spell, _, _, _, _, _, instance = select(10, C_UnitAuras.UnitAuraBySlot(unit, slots[i]))
        if FLAG_AURA[spell] then C.Aura(UnitName(unit), UnitGUID(unit), spell, instance) end
    end
end
local GROUP = { "player" }
for i = 1, 40 do GROUP[#GROUP + 1] = "raid" .. i end
group:SetScript("OnEvent", function(_, event, unit, info)
    if event == "GROUP_ROSTER_UPDATE" or info and info.isFullUpdate then
        if event == "GROUP_ROSTER_UPDATE" then for _, u in ipairs(GROUP) do Scan(u) end else Scan(unit) end
        return
    end
    local added = info and info.addedAuraInstanceIDs
    for i = 1, added and #added or 0 do
        local a = C_UnitAuras.GetAuraDataByAuraInstanceID(unit, added[i], buf)
        if a and FLAG_AURA[a.spellId] then C.Aura(UnitName(unit), UnitGUID(unit), a.spellId, added[i]) end
    end
end)
-- The enemies' roster tells of a GUID it learned.
function C.Learn(name, guid)
    for side, k in pairs(carrier) do
        if k.name == name and k.guid ~= guid then
            k.guid, k.visible = guid, UnitIsVisible(guid) and true or nil
            Stacks(k)
            Follow()
            Draw(side)
        end
    end
end

-- The lines, Horde flag first: its carrier plays for the Alliance.
local FLAGS = { Alliance = { "[Hh]orde [Ff]lag", "[Ww]arsong [Ff]lag" }, Horde = { "[Aa]lliance [Ff]lag", "[Ss]ilverwing [Ff]lag" } }
function C.Line(msg)
    if string.find(msg, "placed at their bases", 1, true) then
        Clear("Alliance")
        return Clear("Horde")
    end
    for side, names in pairs(FLAGS) do
        for _, flag in ipairs(names) do
            local who = string.match(msg, flag .. " was picked up by ([^!%.]+)")
            if who then return Set(side, who) end
            if string.find(msg, flag .. " was dropped") or string.find(msg, flag .. " was returned")
                or string.find(msg, flag .. " was captured") or string.find(msg, "captured the " .. flag) then
                return Clear(side)
            end
        end
    end
end

-- /autopvp efc and fc, and their keys (Key Bindings > AutoPVP): the other side's
-- carrier, or your own.
function C.Target(ours)
    local side = A.MySide()
    local k = carrier[ours and side or A.OTHER[side]]
    if not (k and A.Select(k.name, k.guid)) then
        A.Print(ours and "No flag carrier of ours is known." or "No enemy flag carrier is known.")
    end
end
BINDING_NAME_AUTOPVP_EFC = "Target the enemy flag carrier"
BINDING_NAME_AUTOPVP_FC = "Target our flag carrier"
AutoPVP.Carrier = C.Target

A.OnPlace(function() Follow(); Draw("Alliance"); Draw("Horde") end)
A.OnZone(function()
    if carrier.Alliance or carrier.Horde then
        carrier.Alliance, carrier.Horde = nil, nil
        Follow()
        Draw("Alliance")
        Draw("Horde")
    end
    -- In Warsong Gulch your group's auras are followed; a carrier among them shows now.
    if A.zone.match == "Warsong Gulch" then
        group:RegisterUnitEvent("UNIT_AURA_DELTA", unpack(GROUP))
        group:RegisterEvent("GROUP_ROSTER_UPDATE")
        for _, u in ipairs(GROUP) do Scan(u) end
    else
        group:UnregisterAllEvents()
    end
end)
