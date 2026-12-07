-- AutoPVP: battlegrounds, arenas and the open world with less clicking and more
-- knowledge. Core: the saved table and its places, the zone, the side you play on,
-- unit buttons, movable frames, the warning card and the distance look (gap 1).
-- Doc headings are ClassicAPI's docs/api; "FrameXML" is the client's own code.
if not CLASSIC_API_VERSION then error("AutoPVP needs ClassicAPI.", 0) end
if not GetNampowerVersion then error("AutoPVP needs NamPower.", 0) end

local _, A = ...
AutoPVPDB = AutoPVPDB or {} -- restored first: LoadSavedVariablesFirst
local db = AutoPVPDB
A.db = db
A.GLOSS = "Interface\\AddOns\\AutoPVP\\Textures\\Gloss"
A.MASK = "Interface\\AddOns\\AutoPVP\\Textures\\RoundedMask"

-- What is the same everywhere, and what the play taught: the Arathi ticks and flag
-- spots, the arena match log, which holds share diminishing returns, the last arena
-- team, whether the map's flags place the carriers, the spirit healers' clock, how
-- long a dropped Warsong flag lies.
A.DEFAULTS = { queueOnLogin = false, popAlert = true, minimap = true, minimapAngle = 290 }
local LEARNED = { places = true, ticks = true, spots = true, arenaLog = true, shares = true, lastFoes = true,
    carrierMap = true, waves = true, flagReturn = true }

-- The places: each has its own settings, hidden racials and frame positions (the
-- player, 2026-12-04: "when we make settings for WSG, those settings should be
-- saved just for WSG, and same with the other places"). In the pages' order; a
-- place has the switches its defaults name, and its pages show those.
local function Place(key, name, own)
    own.barWidth, own.barHeight, own.stealth, own.sounds, own.sapClick = 200, 22, true, true, false
    if own.width then -- a match: queued for, with an enemy frame
        own.queue, own.leave, own.rejoin, own.show = false, true, false, true
        own.yards, own.casts, own.trinket, own.targets, own.healers = true, true, true, true, true
    end
    if own.release then -- a battleground: who is in range, and its timers
        own.range, own.start, own.healer, own.objectives = true, true, true, true
    end
    return { key = key, name = name, defaults = own }
end
A.PLACES = {
    Place("wsg", "Warsong Gulch", { teams = "fa", release = true, realm = false, width = 195, height = 25, text = 20,
        carriers = true }),
    Place("ab", "Arathi Basin", { teams = "fa", release = true, realm = false, width = 145, height = 20, text = 15,
        estimate = true, flagWatch = true }),
    Place("av", "Alterac Valley", { release = true, realm = false, width = 210, height = 20, text = 11 }),
    Place("arena", "Arenas", { kind = "skirmish", realm = true, width = 200, height = 32, text = 21,
        power = true, cooldowns = true, pets = true, drink = true, defensives = true }),
    Place("world", "Open World", { spy = true, spyRows = 10 }),
}

-- A nameplate range a match left raised, the game closed before it ended (Arena.lua's Widen).
if db.plateRange then SetCVar("NameplateRange", db.plateRange); db.plateRange = nil end
-- One sweep clears every key nothing owns (KNOWN_PATTERNS KP-64); the pages are
-- registered after the features start, so the defaults are filled now.
local function Fill(t, defaults, tables)
    for key in pairs(t) do
        if defaults[key] == nil and not tables[key] then t[key] = nil end
    end
    for key, value in pairs(defaults) do
        if type(t[key]) ~= type(value) then t[key] = value end
    end
    for key in pairs(tables) do
        if type(t[key]) ~= "table" then t[key] = {} end
    end
end
Fill(db, A.DEFAULTS, LEARNED)
local known = {}
for _, place in ipairs(A.PLACES) do known[place.key] = true end
Fill(db.places, {}, known)
for _, place in ipairs(A.PLACES) do Fill(db.places[place.key], place.defaults, { racials = true, frames = true }) end

-- The chat voice: "AutoPVP" in orange, a short sentence, names in gold.
function A.Print(text) DEFAULT_CHAT_FRAME:AddMessage("|cffff9e38AutoPVP|r " .. text) end
function A.Gold(text) return "|cffffd100" .. text .. "|r" end
function A.Announce(text)
    SendChatMessage(text, A.zone.pvp and "BATTLEGROUND" or GetNumRaidMembers() > 0 and "RAID"
        or GetNumPartyMembers() > 0 and "PARTY" or "SAY")
end
function A.StripRealm(name) return (string.gsub(name, "%-.*$", "")) end
-- A name in its class colour, the realm left off; each made once.
local colored = {}
function A.Colored(name, class)
    local cc = class and RAID_CLASS_COLORS[class]
    if not cc then return A.StripRealm(name) end
    if not colored[name] then
        colored[name] = string.format("|cff%02x%02x%02x%s|r", cc.r * 255, cc.g * 255, cc.b * 255, A.StripRealm(name))
    end
    return colored[name]
end

-- One listener's error does not stop the others.
local function Run(list, a1, a2, a3, a4)
    for i = 1, #list do
        local ok, err = pcall(list[i], a1, a2, a3, a4)
        if not ok then geterrorhandler()(err) end
    end
end
local hub, lists = CreateFrame("Frame"), {}
function A.On(event, fn)
    if not lists[event] then lists[event] = {}; hub:RegisterEvent(event) end
    local list = lists[event]
    list[#list + 1] = fn
end
hub:SetScript("OnEvent", function(_, event, a1, a2, a3, a4) Run(lists[event], a1, a2, a3, a4) end)

-- Where you are, and the settings in use (A.here): your place's, or those of the place
-- being previewed. A.OnZone listeners run at a loading screen (`fresh`) and whenever the
-- place read changes, A.OnPlace ones when other settings are in use or one changed.
local ARENAS = { ["lordaeron arena"] = true, ["sunstrider court"] = true, ["blood ring"] = true }
A.ARENAS = ARENAS
-- Thorn Gorge is 15 a side, as Arathi Basin: it has no page of its own.
local PLACE = { ["Warsong Gulch"] = "wsg", ["Arathi Basin"] = "ab", ["Thorn Gorge"] = "ab", ["Alterac Valley"] = "av" }
A.zone = { place = "world", set = db.places.world, name = "" }
A.place, A.here = "world", db.places.world
local onPlace, onZone, movables = {}, {}, {}
function A.OnPlace(fn) onPlace[#onPlace + 1] = fn end
function A.OnZone(fn) onZone[#onZone + 1] = fn end
function A.Apply()
    for i = 1, #movables do A.Put(movables[i]) end
    Run(onPlace)
end
local function Here()
    A.place = A.previewing or A.zone.place
    A.here = db.places[A.place]
end
-- The preview lifts every frame over the Settings window, which is HIGH and
-- toplevel (ClassicAPI Settings/Blizzard_SettingsPanel.xml:19): under it, the
-- cards could not be seen or dragged (the player, 2026-11-28).
local function Lift()
    for i = 1, #movables do movables[i]:SetFrameStrata(A.previewing and "DIALOG" or movables[i].layer) end
end
-- A place's frames with samples, to drag and size from anywhere. nil ends it.
function A.Preview(place)
    if A.previewing == place then return end
    A.previewing = place
    Lift()
    Here()
    A.Apply()
end

-- The zone text can lag the loading screen by half a second, so it is read again a
-- few times; the instance's own name does not (### GetInstanceInfo). Sunstrider Court
-- is no instance on OctoWoW (IsInInstance false, the player 2026-11-24), so an arena's
-- name alone is enough.
local side, state
local function ReadZone(fresh)
    local z = A.zone
    local instance, kind, _, _, _, _, _, mapID = GetInstanceInfo()
    local inside = IsInInstance()
    z.name, z.mapID = GetRealZoneText() or "", mapID
    z.arena = (inside and IsActiveBattlefieldArena() or ARENAS[string.lower(z.name)]) and true or false
    z.pvp = z.arena or (inside and kind == "pvp") or false
    z.raid = inside and kind == "raid" or false
    -- The battleground you are in, or nil. The zone text can still name it just after
    -- you leave (seen 2026-11-23), so a check for one battleground asks this.
    z.match = z.pvp and not z.arena and (PLACE[instance] and instance or z.name) or nil
    z.place = z.arena and "arena" or z.match and (PLACE[z.match] or "av") or "world"
    z.set = db.places[z.place]
    if fresh then
        side = nil
        if A.previewing then A.previewing = nil; Lift() end
    end
    local was, now = A.place, z.place .. (z.match or "") .. (z.raid and "raid" or "")
    Here()
    if fresh or now ~= state then
        state = now
        Run(onZone, fresh)
    end
    if fresh or A.place ~= was then A.Apply() end
end
local function ReadAgain() ReadZone(false) end
A.On("PLAYER_ENTERING_WORLD", function()
    ReadZone(true)
    for _, at in ipairs({ 0.6, 2.1, 3.6 }) do C_Timer.After(at, ReadAgain) end
end)
A.On("ZONE_CHANGED_NEW_AREA", ReadAgain)

-- The side you play on. Mixed teams put both factions on each side, so your
-- faction is only the first guess; a player seen playing for a side settles
-- it: one of your group is on your side, one you can attack on the other.
local OTHER = { Alliance = "Horde", Horde = "Alliance" }
A.OTHER = OTHER
function A.MySide() return side or UnitFactionGroup("player") end
-- Unit functions take a group member's name (### Unit tokens (names)).
function A.InGroup(name)
    return UnitInRaid(name) or UnitInParty(name) or (string.find(name, "-", 1, true)
        and (UnitInRaid(A.StripRealm(name)) or UnitInParty(A.StripRealm(name)))) or false
end
function A.Token(name)
    return UnitTokenFromName(name, true)
        or (string.find(name, "-", 1, true) and UnitTokenFromName(A.StripRealm(name), true)) or nil
end
function A.SideOf(name)
    if name == UnitName("player") or A.InGroup(name) then return A.MySide() end
    local unit = A.Token(name)
    if unit and UnitIsPlayer(unit) and UnitCanAttack("player", unit) then return OTHER[A.MySide()] end
end
function A.NoteSide(name, playsFor)
    local seen = name and OTHER[playsFor] and A.SideOf(name)
    if seen then side = (seen == A.MySide()) and playsFor or OTHER[playsFor] end
end

-- One of your group, by GUID.
function A.Ours(guid)
    if guid == UnitGUID("player") then return true end
    local name = UnitExists(guid) and UnitName(guid) -- vanillaforge-ignore: visibility-polled (one look when a GUID is asked about)
    return name and A.InGroup(name) and true or false
end

-- Unit buttons (### frame:SetAttribute ... unit-frame mouseover): left targets
-- (or casts the cursor's spell), right focuses, hover is the mouseover. Ctrl and
-- Shift carry a verb the window does not know, so they reach OnClick.
function A.UnitButton(b)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetAttribute("ctrl-type1", "own")
    b:SetAttribute("shift-type1", "own")
end
function A.Bind(b, guid)
    b:SetAttribute("unit", guid)
    b:SetAttribute("type1", guid and "target" or nil)
    b:SetAttribute("type2", guid and "focus" or nil)
end
-- A name with no GUID yet: one off-screen unit button selects it.
local selector
function A.Select(name, guid, button)
    local unit = guid and UnitExists(guid) and guid or (name and A.Token(name)) -- vanillaforge-ignore: visibility-polled (at a click)
    if not unit then return false end
    if not selector then
        selector = CreateFrame("Button", "AutoPVP_Selector", UIParent)
        selector:SetWidth(1)
        selector:SetHeight(1)
        selector:SetPoint("BOTTOMRIGHT", UIParent, "TOPLEFT", -10, 10)
        A.UnitButton(selector)
        selector:SetAttribute("type1", "target")
        selector:SetAttribute("type2", "focus")
    end
    selector:SetAttribute("unit", unit)
    selector:Click(button == "RightButton" and "RightButton" or "LeftButton")
    selector:SetAttribute("unit", nil)
    return true
end

-- Movable frames: each place keeps its own positions, as x, y from UIParent's top
-- left, so the client keeps none (### frame:SetDontSavePosition). Nothing reads a
-- position at login (KP-66): one is read only when a drag ends.
function A.Put(f)
    local p = A.here.frames[f:GetName()]
    f:ClearAllPoints()
    if p then
        f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", p[1], p[2])
    else
        f:SetPoint(f.home[1], UIParent, f.home[1], f.home[2], f.home[3])
    end
end
-- The enemy frame (`still`) is dragged only out of combat, asked the moment the drag
-- starts (a lock kept by events stayed shut after a match left in combat, 2026-11-29).
local function Drag(f)
    if not (f.still and UnitAffectingCombat("player")) then f:StartMoving() end
end
local function Drop(f)
    f:StopMovingOrSizing()
    f:SetUserPlaced(false)
    local x, y = f:GetLeft(), f:GetTop()
    if not x then return end
    A.here.frames[f:GetName()] = { x, y - UIParent:GetTop() }
    A.Put(f)
end
-- `handle` (the frame itself or a row on it) drags the frame.
function A.DragBy(handle, f)
    handle:RegisterForDrag("LeftButton")
    handle:SetScript("OnDragStart", function() Drag(f) end)
    handle:SetScript("OnDragStop", function() Drop(f) end)
end
function A.Movable(f, point, x, y, layer, still)
    f.home, f.layer, f.still = { point, x, y }, layer or "MEDIUM", still
    f:SetFrameStrata(f.layer)
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetDontSavePosition(true)
    A.DragBy(f, f)
    movables[#movables + 1] = f
    A.Put(f)
end
function A.Surface(f, alpha)
    local back = f:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints(f)
    back:SetTexture(0, 0, 0, alpha or 0.6)
    return back
end
function A.Text(parent, size, bold)
    local fs = parent:CreateFontString(nil, "OVERLAY")
    fs:SetFont("Fonts\\ARIALN.TTF", size, bold and "THICKOUTLINE" or "OUTLINE")
    return fs
end
-- Built once: a redraw on every health change makes no strings.
A.PCT = {}
for i = 0, 100 do A.PCT[i] = i .. "%" end

-- A warning card: icon, title and text; hides after 4.5 s. A click selects the
-- enemy, Ctrl-click announces.
function A.Card(name, y)
    local c = CreateFrame("Button", name, UIParent)
    c:SetWidth(240)
    c:SetHeight(44)
    A.Movable(c, "TOP", 0, y, "HIGH")
    A.UnitButton(c)
    A.Surface(c, 0.75)
    c.icon = c:CreateTexture(nil, "ARTWORK")
    c.icon:SetWidth(36)
    c.icon:SetHeight(36)
    c.icon:SetPoint("LEFT", c, "LEFT", 4, 0)
    c.title = A.Text(c, 15)
    c.title:SetPoint("TOPLEFT", c.icon, "TOPRIGHT", 6, -2)
    c.line = A.Text(c, 12)
    c.line:SetPoint("BOTTOMLEFT", c.icon, "BOTTOMRIGHT", 6, 2)
    -- A unit button's click with no verb of its own reaches its handler with no
    -- arguments (ClassicAPI's chained OnClick; seen in play 2026-11-23): here and on
    -- every row, the frame comes from the closure, the button from GetMouseButtonClicked.
    c:SetScript("OnClick", function()
        if not IsControlKeyDown() then
            A.Select(c.who, c.guid, GetMouseButtonClicked())
        elseif c.say then
            A.Announce(c.say)
        end
    end)
    c:Hide()
    -- hold: the card stands until it is hidden; c.after runs when a timed one goes.
    function c:Warn(title, text, icon, who, guid, say, hold)
        self.title:SetText(title)
        self.line:SetText(text)
        self.icon:SetTexture(icon)
        self.who, self.guid, self.say = who, guid, say
        A.Bind(self, guid)
        self:Show()
        if self.timer then self.timer:Cancel(); self.timer = nil end
        if not hold then
            self.timer = C_Timer.NewTimer(4.5, function()
                self.timer = nil
                self:Hide()
                if self.after then self.after() end
            end)
        end
    end
    return c
end

-- GAP: no event when a unit's distance changes (UNIT_DISTANCE_CHECK_UPDATE is
-- for your group, at 250 yards); a DLL should give a distance threshold event
-- for a unit or GUID. One look ten times a second, so the yards move smoothly
-- (the player, 2026-11-23: "clunky" at twice a second), and only while an owner
-- has someone in view (### UnitDistanceSquared(unit)). A.lookTick counts the
-- looks; the line of sight, a ray through the world, is read every fifth.
local looks, ticker = {}, nil
A.lookTick = 0
local function Look()
    A.lookTick = A.lookTick + 1
    for _, fn in pairs(looks) do fn() end
end
function A.WatchDistance(owner, fn)
    looks[owner] = fn
    if next(looks) and not ticker then
        ticker = C_Timer.NewTicker(0.1, Look)
    elseif not next(looks) and ticker then
        ticker:Cancel()
        ticker = nil
    end
end
-- A group member gives (0, true) also when his distance is not known (another
-- map, no place sent yet); only a unit in view really stands at 0. One out of view
-- is measured at the last place the server sent. `visible`: whether he is in view,
-- which each caller follows by UNIT_VISIBILITY_CHANGED.
function A.Yards(unit, visible)
    local d, measured = UnitDistanceSquared(unit)
    if measured and (d > 0 or visible) then return math.sqrt(d) end
end
-- "24 yd", each text made once. Battlegrounds: white to 150 yards, orange beyond
-- (the player, 2026-11-27). Arenas and the open world: green to 30, gold to 60,
-- orange beyond. Grey when a wall or hill is between you.
local CLOSE, WIDE, BLOCKED = {}, {}, {}
function A.YardText(yards, blocked)
    if not yards then return "" end
    local n = math.floor(yards + 0.5)
    local close = A.place == "arena" or A.place == "world"
    local cache = blocked and BLOCKED or close and CLOSE or WIDE
    local text = cache[n]
    if not text then
        text = (blocked and "|cff808080" or close and (n <= 30 and "|cff59ff72" or n <= 60 and "|cffffd100" or "|cffff7733")
            or n <= 150 and "|cffffffff" or "|cffff7733") .. n .. " yd|r"
        if n <= 300 then cache[n] = text end
    end
    return text
end
-- UnitXP's line of sight (dllmain.cpp "inSight": true, false, or nil when it
-- cannot tell). UNVERIFIED: that UnitXP takes a GUID for the unit; nil leaves the
-- yards in their colour.
function A.Blocked(unit)
    return UnitXP and UnitXP("inSight", "player", unit) == false or false
end
