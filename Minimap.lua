-- AutoPVP: the minimap button. Click: a menu (the queues, and this place's frames and
-- sounds); right-click: the page; drag: round the minimap, the angle saved. The tooltip says
-- what you are queued for. AutoLazy's tray takes it in like any other minimap button.
local _, A = ...
local db = A.db
local Q = A.Queue
local RADIUS = 80 -- UNVERIFIED with a square minimap (Tweaks): there the tray holds it

local button = CreateFrame("Button", "AutoPVP_Minimap", Minimap)

local function Place()
    local angle = math.rad(db.minimapAngle)
    button:ClearAllPoints()
    button:SetPoint("CENTER", Minimap, "CENTER", RADIUS * math.cos(angle), RADIUS * math.sin(angle))
end

-- While dragged only: the angle from the minimap's centre to the pointer.
local function Drag()
    local x, y = GetCursorPosition()
    local scale, cx, cy = Minimap:GetEffectiveScale(), Minimap:GetCenter()
    db.minimapAngle = math.floor(math.deg(math.atan2(y / scale - cy, x / scale - cx)) + 0.5)
    Place()
end

-- The menu (XMLUtil.md, Menus and dropdowns), built each time it opens. A switch goes
-- through the page's setting, so the page and the frames follow it.
local function Menu(_, root)
    local place, set = A.zone.place, A.zone.set
    root:CreateTitle("AutoPVP")
    if not A.zone.pvp then
        local picked = false
        for _, map in ipairs(Q.ORDER) do picked = picked or Q.Picked(map) end
        if picked then root:CreateButton("Queue now", function() Q.QueueAll() end) end
        for _, map in ipairs(Q.ORDER) do
            local label = map == "Arena" and "Arena: " .. Q.ArenaLabel() or map
            if Q.Held(map) then label = label .. " (in queue)" end
            root:CreateButton(label, function() Q.QueueAll(map) end)
        end
        root:CreateButton("Leave queues", function() Q.LeaveQueues() end)
        root:CreateDivider()
    end
    local function Tick(key, label)
        root:CreateCheckbox(label, function() return set[key] end,
            function() Settings.SetValue("AutoPVP_" .. place .. "_" .. key, not set[key]) end)
    end
    if place == "world" then Tick("spy", "Spy list") else Tick("show", "Enemy frame") end
    Tick("stealth", "Stealth card")
    Tick("sounds", "Warning sounds")
    root:CreateCheckbox("Preview frames", function() return A.previewing ~= nil end,
        function() A.Preview(not A.previewing and place or nil) end)
    root:CreateButton("Settings", A.OpenPage)
end

-- The tooltip: each queue you are in, and how long you have waited.
local STATUS = { queued = "in queue", confirm = "ready to enter", active = "playing" }
local function Tip()
    GameTooltip:SetOwner(button, "ANCHOR_LEFT")
    GameTooltip:SetText("AutoPVP")
    local any = false
    for i = 1, MAX_BATTLEFIELD_QUEUES do
        local status, name = GetBattlefieldStatus(i)
        if STATUS[status] then
            any = true
            local text = Q.Map(name) .. ": " .. STATUS[status]
            if status == "queued" then
                local waited = math.floor(GetBattlefieldTimeWaited(i) / 1000)
                text = text .. string.format(" %d:%02d", math.floor(waited / 60), waited % 60)
            end
            GameTooltip:AddLine(text, 1, 0.62, 0.22)
        end
    end
    if not any then GameTooltip:AddLine("In no queue", 0.6, 0.6, 0.6) end
    GameTooltip:AddLine("Click: queue and switches. Right-click: settings. Drag: move.", 1, 1, 1)
    GameTooltip:Show()
end

button:SetSize(32, 32)
button:SetFrameStrata("MEDIUM")
button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
button:RegisterForDrag("LeftButton")
local icon = button:CreateTexture(nil, "BACKGROUND")
icon:SetSize(20, 20)
icon:SetPoint("CENTER", button, "CENTER", 0, 1)
icon:SetTexture("Interface\\AddOns\\AutoPVP\\media\\AutoPVP-Icon") -- two crossed swords in a ring
local border = button:CreateTexture(nil, "OVERLAY")
border:SetSize(54, 54)
border:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0)
border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
button:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
-- The button by GetMouseButtonClicked: ClassicAPI's chained OnClick may call the
-- handler with no arguments (seen in play, 2026-11-23).
button:SetScript("OnClick", function()
    GameTooltip:Hide()
    if GetMouseButtonClicked() == "RightButton" then A.OpenPage() else MenuUtil.CreateContextMenu(button, Menu) end
end)
button:SetScript("OnEnter", Tip)
button:SetScript("OnLeave", function() GameTooltip:Hide() end)
button:SetScript("OnDragStart", function(self) GameTooltip:Hide(); self:SetScript("OnUpdate", Drag) end)
button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
button:SetScript("OnHide", function(self) self:SetScript("OnUpdate", nil) end)
Place()

-- The page's switch.
function A.MinimapButton() button:SetShown(db.minimap) end
A.MinimapButton()
