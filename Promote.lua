-- AutoPVP: Alterac Valley's raid. While you lead it, everyone else is made an assistant
-- (the player, 2026-12-11: "if I get Leader then AutoBG promotes everyone", a switch on
-- the Alterac Valley page). As the game's raid window does it: the roster's name to
-- PromoteToAssistant (FrameXML Blizzard_RaidUI.lua:319, UnitPopup.lua:647); rank 0 is a
-- member, 1 an assistant, 2 the leader (UnitPopup.lua:391). One request is out at a time
-- and the next goes when the roster shows its answer (RAID_ROSTER_UPDATE, which the raid
-- window follows for ranks and for who is online: RaidFrame.lua:9), so the server is
-- never sent 39 at once. One still a member (no answer in 2 s, or back in the raid after
-- leaving it) is asked again 10 s after his last ask, three times in a row at most: asked
-- once only, Fugdig-NZ stayed a member all match (the player, 2026-12-11).
local _, A = ...
local ANSWER, AGAIN, TRIES = 2, 10, 3
local raid = CreateFrame("Frame")
-- The name asked about and not yet answered; each member's asks in a row with no
-- assist, and the last one's time; whether you lead, and whether chat was told.
local out, tries, askedAt, leading, told = nil, {}, {}, false, false
local timer -- the one wake: an answer given up on, or the next ask due
local Next

local function Wake(seconds, fn)
    if timer then timer:Cancel() end
    timer = seconds and C_Timer.NewTimer(seconds, fn) or nil
end
local function Due() timer = nil; Next() end
local function GiveUp()
    timer = nil
    if tries[out] >= TRIES then A.Print(A.Gold(out) .. " could not be made an assistant (asked three times).") end
    out = nil
    Next()
end

function Next()
    local lead = IsRaidLeader() and true or false
    if lead and not leading then table.wipe(tries); told = false end
    leading = lead
    if not lead then out = nil; return Wake(nil) end
    local me, now, pick, soonest = UnitName("player"), GetTime(), nil, nil
    for i = 1, GetNumRaidMembers() do
        local name, rank, _, _, _, _, _, online = GetRaidRosterInfo(i)
        if rank ~= 0 then
            if name and tries[name] then tries[name] = nil end -- has it: back after leaving, he is asked afresh
        elseif name and online and name ~= me then
            if name == out then return end -- its answer has not come yet
            local n = tries[name] or 0
            local due = n > 0 and askedAt[name] + AGAIN or now
            if n >= TRIES then -- given up on
            elseif due <= now then pick = pick or name
            elseif not soonest or due < soonest then soonest = due end
        end
    end
    out = pick
    if not pick then return Wake(soonest and soonest - now, Due) end
    if not told then told = true; A.Print("You lead the raid: making everyone an assistant.") end
    tries[pick], askedAt[pick] = (tries[pick] or 0) + 1, now
    PromoteToAssistant(pick)
    Wake(ANSWER, GiveUp)
end
raid:SetScript("OnEvent", Next)

-- Only in Alterac Valley with the switch on: elsewhere, or off, the roster is not followed.
local function Sync()
    if A.zone.match == "Alterac Valley" and A.zone.set.promote then
        raid:RegisterEvent("RAID_ROSTER_UPDATE") -- vanillaforge-ignore: roster-event-pair (the ranks: GROUP_ROSTER_UPDATE is "members changed", Events.md)
        raid:RegisterEvent("PARTY_LEADER_CHANGED")
        Next()
    else
        raid:UnregisterAllEvents()
        out, leading = nil, false
        Wake(nil)
    end
end
A.OnZone(Sync)
A.OnPlace(Sync)
