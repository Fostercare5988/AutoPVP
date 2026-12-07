-- AutoPVP pets: the enemy pets of an arena under the enemy frame, one per owner, followed
-- by GUID; dim out of view; a click targets. A pet or totem also names its owner.
local _, A = ...
local R = A.Roster
local P = {}
A.Pets = P
local pets, order, pending = {}, {}, {}
local list = CreateFrame("Frame", "AutoPVP_Pets", UIParent)
list:SetPoint("TOPLEFT", AutoPVP_Enemies, "BOTTOMLEFT", 0, -10)
list:SetWidth(150)
list:SetHeight(1)
list:Hide()
local watch = CreateFrame("Frame")
local rows, guids, rowOf = {}, {}, {}
local EVENTS = { "UNIT_HEALTH", "UNIT_VISIBILITY_CHANGED", "UNIT_NAME_UPDATE" }
-- One pet's health: its health event, many a second in a fight, writes the bar
-- only. Its view comes with its own event; the names are written when the list
-- or a name changes.
local function Fill(r, p)
    local max = UnitHealthMax(p.guid)
    r.health:SetValue(max and max > 0 and UnitHealth(p.guid) / max or 1)
end
local function Seen(r, visible) r:SetAlpha(visible and 1 or 0.45) end
local function Name(r, p)
    r.text:SetText((UnitName(p.guid) or p.name) .. "  |cffaaaaaa" .. A.StripRealm(UnitName(p.owner) or "?") .. "|r")
end
local function Row(i)
    local r = CreateFrame("Button", nil, list)
    A.UnitButton(r)
    r:SetWidth(150)
    r:SetHeight(16)
    r:SetPoint("TOPLEFT", list, "TOPLEFT", 0, -(i - 1) * 18)
    r.health = CreateFrame("StatusBar", nil, r)
    r.health:SetStatusBarTexture(A.GLOSS)
    r.health:SetAllPoints(r)
    r.health:SetMinMaxValues(0, 1)
    r.health:SetStatusBarColor(0.55, 0.4, 0.25)
    r.text = A.Text(r.health, 11)
    r.text:SetPoint("LEFT", r, "LEFT", 4, 0)
    rows[i] = r
    return r
end
-- The list when a pet comes or goes.
-- With its switch off no pet is followed: the list stays empty.
local function Draw()
    for i = #order, 1, -1 do order[i], guids[i] = nil, nil end
    table.wipe(rowOf)
    if A.here.pets then
        for _, p in pairs(pets) do order[#order + 1] = p; guids[#guids + 1] = p.guid end
    end
    for i = 1, math.max(#order, #rows) do
        local p, r = order[i], rows[i] or Row(i)
        local guid = p and p.guid or nil
        if r.bound ~= guid then r.bound = guid; A.Bind(r, guid) end
        r.pet = p
        if p then
            rowOf[guid] = r
            Fill(r, p)
            Seen(r, UnitIsVisible(guid))
            Name(r, p)
        end
        r:SetShown(p and true or false)
    end
    list:SetHeight(math.max(1, #order * 18))
    list:SetShown(#order > 0 and A.here.pets or false)
    for _, event in ipairs(EVENTS) do
        if #guids > 0 then watch:RegisterGUIDEvent(event, unpack(guids)) else watch:UnregisterGUIDEvent(event) end
    end
end
watch:SetScript("OnEvent", function(_, event, guid, visible)
    local r = rowOf[guid]
    if not r then return end
    Fill(r, r.pet)
    if event == "UNIT_HEALTH" then return end
    if event == "UNIT_VISIBILITY_CHANGED" then Seen(r, visible) end
    Name(r, r.pet)
end)
-- An owner the client does not have as a unit yet (his totem or pet is in view,
-- he is not): his row comes from the name cache now (A.Arena.Owner), and the sweep
-- looks again until he is in view (his race, on a cache miss his name).
local function Owner(owner)
    if UnitExists(owner) then R.Sight(owner, "owner") else pending[owner] = true end
    A.Arena.Owner(owner)
end
-- A pet or totem seen (plate, target, mouseover, an aura it cast): a totem names its
-- shaman (### UnitOwnerGUID: "pet/guardian/totem"), a pet gets a row; either way
-- its owner joins the roster.
function P.Sight(unit)
    if not UnitIsMinion(unit) then return end
    local owner, guid = UnitOwnerGUID(unit), UnitGUID(unit)
    if not owner or A.Ours(owner) then return end
    if UnitCreatureType(unit) == "Totem" then return Owner(owner) end
    if not guid or (pets[owner] and pets[owner].guid == guid) then return end
    pets[owner] = { guid = guid, owner = owner, name = UnitName(unit) }
    Owner(owner)
    Draw()
end
-- An owner now in view: his name goes on his pet's row.
function P.Resolve()
    local found
    for owner in pairs(pending) do
        if UnitExists(owner) then pending[owner], found = nil, true; R.Sight(owner, "owner")
        else A.Arena.Owner(owner) end
    end
    if found then Draw() end
end
-- Its switch on the Arenas page.
A.OnPlace(Draw)
function P.Reset()
    if not next(pets) and not next(pending) then return end
    table.wipe(pets)
    table.wipe(pending)
    Draw()
end
