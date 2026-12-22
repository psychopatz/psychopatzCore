-- Gameplay-policy-agnostic collective corridor coordinator.
-- Owns shared immutable macro route, dynamic subgroup clustering, O(1) leader
-- failover, PlanSnapshot, and windowed bottleneck reservation tokens.

local Bottleneck = require
    "PsychopatzCore/Travel/PsychopatzGroupBottleneckQueue"
local Clustering = require
    "PsychopatzCore/Travel/PsychopatzGroupSubgroupClustering"

local Coordinator = {}

Coordinator.SPLIT_THRESHOLD = 24
Coordinator.MERGE_THRESHOLD = 16
Coordinator.STALL_SPLIT_LIMIT = 2
Coordinator.BOTTLENECK_LEASE_MS = Bottleneck.BOTTLENECK_LEASE_MS
Coordinator.BOTTLENECK_MAX_WINDOW = Bottleneck.BOTTLENECK_MAX_WINDOW

Coordinator.PackTileKey = Bottleneck.PackTileKey
Coordinator.AcquireBottleneckToken = Bottleneck.AcquireBottleneckToken
Coordinator.ReleaseBottleneckToken = Bottleneck.ReleaseBottleneckToken
Coordinator.ResetBottleneckTokens = Bottleneck.ResetBottleneckTokens

local groupsByKey = {}

local function ensureDefaultSubgroup(group)
    local sub = group.subgroups["main"]
    if not sub then
        sub = { id = "main", leaderId = nil, memberOrder = {}, portal = nil }
        group.subgroups["main"] = sub
    end
    return sub
end

function Coordinator.New(groupKey, route, options)
    options = type(options) == "table" and options or {}
    local group = {
        groupKey = tostring(groupKey or "group"),
        route = route,
        planRevision = tonumber(options.planRevision) or 1,
        nextSubSeq = 1,
        members = {},
        memberOrder = {},
        subgroups = {},
    }
    ensureDefaultSubgroup(group)
    return group
end

function Coordinator.GetOrCreate(groupKey, route, options)
    local key = tostring(groupKey or "group")
    local existing = groupsByKey[key]
    if existing then
        if route ~= nil and existing.route ~= route then
            existing.route = route
            existing.planRevision = existing.planRevision + 1
            for _, sub in pairs(existing.subgroups) do
                sub.portal = nil
            end
        end
        return existing, false
    end
    local created = Coordinator.New(key, route, options)
    groupsByKey[key] = created
    return created, true
end

function Coordinator.Get(groupKey)
    return groupsByKey[tostring(groupKey or "")]
end

function Coordinator.Remove(groupKey)
    local key = tostring(groupKey or "")
    local had = groupsByKey[key] ~= nil
    groupsByKey[key] = nil
    return had
end

function Coordinator.Reset()
    groupsByKey = {}
    Bottleneck.ResetBottleneckTokens()
end

function Coordinator.RegisterMember(group, memberId, x, y, z, state, now)
    if not group or memberId == nil then return nil end
    local id = tostring(memberId)
    local m = group.members[id]
    if m then
        m.x = tonumber(x) or m.x
        m.y = tonumber(y) or m.y
        m.z = tonumber(z) or m.z
        if state ~= nil then
            Coordinator.SetMemberState(group, id, state, "reregister", now)
        end
        return m
    end
    local sub = ensureDefaultSubgroup(group)
    m = {
        id = id,
        x = tonumber(x) or 0,
        y = tonumber(y) or 0,
        z = tonumber(z) or 0,
        state = tostring(state or "active"),
        stallCount = 0,
        joinedAt = tonumber(now) or 0,
        subgroupId = sub.id,
        slotIndex = #sub.memberOrder,
    }
    group.members[id] = m
    group.memberOrder[#group.memberOrder + 1] = id
    sub.memberOrder[#sub.memberOrder + 1] = id
    Clustering.ElectSubgroupLeader(group, sub)
    return m
end

function Coordinator.RemoveMember(group, memberId)
    if not group or memberId == nil then return false end
    local id = tostring(memberId)
    local m = group.members[id]
    if not m then return false end
    local sub = group.subgroups[m.subgroupId]
    group.members[id] = nil
    Clustering.RemoveFromArray(group.memberOrder, id)
    if sub then
        Clustering.RemoveFromArray(sub.memberOrder, id)
        if #sub.memberOrder == 0 and sub.id ~= "main" then
            group.subgroups[sub.id] = nil
        else
            Clustering.ElectSubgroupLeader(group, sub)
        end
    end
    if #group.memberOrder == 0 and groupsByKey[group.groupKey] == group then
        groupsByKey[group.groupKey] = nil
    end
    return true
end

function Coordinator.UpdateMemberPosition(group, memberId, x, y, z)
    local m = group and memberId ~= nil and group.members[tostring(memberId)] or nil
    if not m then return false end
    m.x = tonumber(x) or m.x
    m.y = tonumber(y) or m.y
    m.z = tonumber(z) or m.z
    return true
end

function Coordinator.SetMemberState(group, memberId, state, reason, _now)
    local m = group and memberId ~= nil and group.members[tostring(memberId)] or nil
    if not m then return false end
    local nextState = tostring(state or "active")
    if m.state == nextState then return true end
    m.state = nextState
    m.lastStateReason = reason
    if nextState == "active" then
        m.stallCount = 0
    end
    local sub = group.subgroups[m.subgroupId]
    if sub then
        Clustering.ElectSubgroupLeader(group, sub)
    end
    return true
end

function Coordinator.ReportMemberStall(group, memberId, now)
    local m = group and memberId ~= nil and group.members[tostring(memberId)] or nil
    if not m then return false, 0 end
    m.stallCount = (tonumber(m.stallCount) or 0) + 1
    if m.stallCount >= Coordinator.STALL_SPLIT_LIMIT then
        Coordinator.SetMemberState(group, m.id, "straggler", "local_stall_split", now)
        Coordinator.Recluster(group, now)
        return true, m.stallCount
    end
    return false, m.stallCount
end

function Coordinator.Recluster(group, _now)
    return Clustering.Recluster(
        group, Coordinator.SPLIT_THRESHOLD, Coordinator.MERGE_THRESHOLD
    )
end

function Coordinator.SetSubgroupPortal(group, subgroupId, px, py, pz, hx, hy, atLoadedEdge, now)
    local sub = group and group.subgroups[subgroupId or "main"] or nil
    if not sub then return false end
    sub.portal = {
        x = tonumber(px),
        y = tonumber(py),
        z = tonumber(pz) or 0,
        headingX = tonumber(hx) or 0,
        headingY = tonumber(hy) or 0,
        atLoadedEdge = atLoadedEdge == true,
        updatedAt = tonumber(now) or 0,
    }
    group.planRevision = group.planRevision + 1
    return true
end

function Coordinator.GetPlanSnapshot(group, subgroupId)
    if not group then return nil end
    local sub = group.subgroups[subgroupId or "main"] or ensureDefaultSubgroup(group)
    local leaderId = Clustering.ElectSubgroupLeader(group, sub)
    local portal = sub.portal
    return {
        planRevision = group.planRevision,
        route = group.route,
        subgroupId = sub.id,
        leaderId = leaderId,
        portalX = portal and portal.x or nil,
        portalY = portal and portal.y or nil,
        portalZ = portal and portal.z or nil,
        headingX = portal and portal.headingX or 0,
        headingY = portal and portal.headingY or 0,
        atLoadedEdge = portal and portal.atLoadedEdge == true or false,
    }
end

return Coordinator
