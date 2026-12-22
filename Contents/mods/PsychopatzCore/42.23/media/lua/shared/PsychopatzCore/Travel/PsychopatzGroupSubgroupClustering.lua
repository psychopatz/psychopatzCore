-- Subgroup clustering (split > 24t / >= 2 stalls, merge <= 16t) for
-- PsychopatzGroupCorridorCoordinator.

local Clustering = {}

local function distSq2(ax, ay, bx, by)
    local dx = (tonumber(bx) or 0) - (tonumber(ax) or 0)
    local dy = (tonumber(by) or 0) - (tonumber(ay) or 0)
    return (dx * dx) + (dy * dy)
end

function Clustering.IsActiveState(state)
    return state == "active" or state == "local_egress"
end

function Clustering.RemoveFromArray(arr, value)
    for i = #arr, 1, -1 do
        if arr[i] == value then
            table.remove(arr, i)
        end
    end
end

function Clustering.ElectSubgroupLeader(group, sub)
    if not sub then return nil end
    local cur = sub.leaderId and group.members[sub.leaderId] or nil
    if cur and Clustering.IsActiveState(cur.state) then
        return cur.id
    end
    local prevLeader = sub.leaderId
    local nextLeader = nil
    for i = 1, #sub.memberOrder do
        local mid = sub.memberOrder[i]
        local m = group.members[mid]
        if m and Clustering.IsActiveState(m.state) then
            nextLeader = mid
            break
        end
    end
    sub.leaderId = nextLeader
    if prevLeader ~= nextLeader then
        group.planRevision = group.planRevision + 1
    end
    return nextLeader
end

local function moveMemberToSubgroup(group, m, targetSub)
    local oldSub = group.subgroups[m.subgroupId]
    if oldSub == targetSub then return end
    if oldSub then
        Clustering.RemoveFromArray(oldSub.memberOrder, m.id)
        if #oldSub.memberOrder == 0 and oldSub.id ~= "main" then
            group.subgroups[oldSub.id] = nil
        else
            Clustering.ElectSubgroupLeader(group, oldSub)
        end
    end
    m.subgroupId = targetSub.id
    targetSub.memberOrder[#targetSub.memberOrder + 1] = m.id
    Clustering.ElectSubgroupLeader(group, targetSub)
end

function Clustering.Recluster(group, splitThreshold, mergeThreshold)
    if not group then return 0 end
    local splitSq = splitThreshold * splitThreshold
    local mergeSq = mergeThreshold * mergeThreshold
    local changes = 0

    local toSplit = {}
    for i = 1, #group.memberOrder do
        local m = group.members[group.memberOrder[i]]
        if m then
            local sub = group.subgroups[m.subgroupId]
            local leaderId = sub and Clustering.ElectSubgroupLeader(group, sub) or nil
            local leader = leaderId and group.members[leaderId] or nil
            if m.state == "straggler" and sub and #sub.memberOrder > 1 then
                toSplit[#toSplit + 1] = m
            elseif Clustering.IsActiveState(m.state) and leader and leader.id ~= m.id
                and distSq2(m.x, m.y, leader.x, leader.y) > splitSq
            then
                toSplit[#toSplit + 1] = m
            end
        end
    end
    for i = 1, #toSplit do
        local m = toSplit[i]
        local subId = "sub:" .. tostring(group.nextSubSeq)
        group.nextSubSeq = group.nextSubSeq + 1
        local newSub = {
            id = subId,
            leaderId = m.id,
            memberOrder = {},
            portal = nil,
        }
        group.subgroups[subId] = newSub
        moveMemberToSubgroup(group, m, newSub)
        changes = changes + 1
    end

    local subList = {}
    for _, sub in pairs(group.subgroups) do
        if #sub.memberOrder > 0 and Clustering.ElectSubgroupLeader(group, sub) then
            subList[#subList + 1] = sub
        end
    end
    if #subList > 1 then
        local mainSub = group.subgroups["main"]
        for i = 1, #subList do
            local a = subList[i]
            local la = a.leaderId and group.members[a.leaderId] or nil
            if la and group.subgroups[a.id] then
                for j = i + 1, #subList do
                    local b = subList[j]
                    local lb = b.leaderId and group.members[b.leaderId] or nil
                    if lb and group.subgroups[b.id]
                        and distSq2(la.x, la.y, lb.x, lb.y) <= mergeSq
                    then
                        local dst, src = a, b
                        if b == mainSub then dst, src = b, a end
                        local copy = {}
                        for k = 1, #src.memberOrder do copy[k] = src.memberOrder[k] end
                        for k = 1, #copy do
                            local mem = group.members[copy[k]]
                            if mem then
                                if mem.state == "straggler" then
                                    mem.state = "active"
                                    mem.stallCount = 0
                                end
                                moveMemberToSubgroup(group, mem, dst)
                            end
                        end
                        changes = changes + 1
                    end
                end
            end
        end
    end

    for _, sub in pairs(group.subgroups) do
        for idx = 1, #sub.memberOrder do
            local mem = group.members[sub.memberOrder[idx]]
            if mem then mem.slotIndex = idx - 1 end
        end
    end
    if changes > 0 then
        group.planRevision = group.planRevision + 1
    end
    return changes
end

return Clustering
