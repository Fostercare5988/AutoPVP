-- AutoPVP: Alterac Valley's raid. While you lead it, everyone else is made an assistant
-- (the player, 2026-12-11: "if I get Leader then AutoBG promotes everyone", a switch on
-- the Alterac Valley page). As the game's raid window does it: the roster's name to
-- PromoteToAssistant (FrameXML Blizzard_RaidUI.lua:319, UnitPopup.lua:647); rank 0 is a
-- member, 1 an assistant, 2 the leader (UnitPopup.lua:391). One request is out at a time
-- and the next goes when the roster shows its answer (RAID_ROSTER_UPDATE, which the raid
-- window's ranks follow), so the server is never sent 39 at once.
local _, A = ...
local raid = CreateFrame("Frame")
-- The name asked about and not yet answered; who was asked since you got the lead;
-- whether you lead.
local out, asked, leading = nil, {}, false

local function Next()
    local lead = IsRaidLeader() and true or false
    if lead and not leading then table.wipe(asked) end -- someone demoted meanwhile is asked again
    leading = lead
    if not lead then out = nil; return end
    local pick
    for i = 1, GetNumRaidMembers() do
        local name, rank, _, _, _, _, _, online = GetRaidRosterInfo(i)
        if name and rank == 0 then
            if name == out then return end -- its answer has not come yet
            if online and not asked[name] then pick = pick or name end
        end
    end
    out = pick
    if not pick then return end
    if not next(asked) then A.Print("You lead the raid: making everyone an assistant.") end
    asked[pick] = true
    PromoteToAssistant(pick)
    -- No answer in 2 s (refused, or he left): he stays as he is and the next is asked.
    C_Timer.After(2, function() if out == pick then out = nil; Next() end end)
end
raid:SetScript("OnEvent", Next)

-- Only in Alterac Valley with the switch on: elsewhere, or off, the roster is not followed.
local function Sync()
    if A.zone.match == "Alterac Valley" and A.zone.set.promote then
        raid:RegisterEvent("RAID_ROSTER_UPDATE")
        raid:RegisterEvent("PARTY_LEADER_CHANGED")
        Next()
    else
        raid:UnregisterAllEvents()
        out, leading = nil, false
    end
end
A.OnZone(Sync)
A.OnPlace(Sync)
