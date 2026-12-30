-- First-class World Entity Binding & Target-Scope Resolver (PsychopatzCore).
-- Grounds events in real SurvivorWorld entities (hostile LOOTER groups, caravans,
-- neighbor settlements) instead of fake spawned actors. Handles proximity lookup,
-- approach-corridor anchoring, casualty/rout auto-resolution, and 1-hop neighbor
-- chain resolution. 100% RAM-derived, Kahlua2-safe Lua 5.1.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Diplomacy = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldDiplomacy"
local SettlementOps = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldSettlementOps"

local SpatialEvents = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldEvents"
local Archetypes = require "PsychopatzCore/WorldEvents/PsychopatzEventArchetypeRegistry"

PsychopatzCore = PsychopatzCore or {}
local Binding = rawget(PsychopatzCore, "EventWorldBinding") or {}
PsychopatzCore.EventWorldBinding = Binding

Binding.VERSION = 1
Binding.VALID_KINDS = {
    hostile_group = true,
    caravan_group = true,
    neighbor_settlement = true,
}
Binding.VALID_TARGET_SCOPES = {
    same = true,
    nearest_friendly_settlement = true,
    nearest_unfortified_settlement = true,
    parent_region = true,
}

local function getWorld(opts)
    if type(opts) == "table" and opts.world then return opts.world end
    local sw = PsychopatzCore and PsychopatzCore.SurvivorWorld or nil
    if sw and type(sw.GetRuntimeRegistry) == "function" then
        return sw.GetRuntimeRegistry()
    end
    return nil
end

local function entityCoords(entity, fallback)
    if type(entity) == "table" then
        local src = type(entity.home) == "table" and entity.home
            or (type(entity.location) == "table" and entity.location)
            or entity
        local x, y = tonumber(src.x), tonumber(src.y)
        if x ~= nil and y ~= nil then return x, y, tonumber(src.z) or 0 end
    end
    if type(fallback) == "table" and tonumber(fallback.x) and tonumber(fallback.y) then
        return tonumber(fallback.x), tonumber(fallback.y), tonumber(fallback.z) or 0
    end
    return nil, nil, 0
end

local function dist2D(x1, y1, x2, y2)
    local dx, dy = (x2 - x1), (y2 - y1)
    return math.sqrt(dx * dx + dy * dy)
end

function Binding.CountLivingMembers(group, actorsRegistry)
    if type(group) ~= "table" then return 0, 0 end
    local ids = type(group.memberActorIDs) == "table" and group.memberActorIDs
        or (type(group.memberIds) == "table" and group.memberIds) or {}
    local total = #ids
    if total == 0 then
        local pop = math.max(0, math.floor(tonumber(group.population) or 0))
        return pop, pop
    end
    local reg = actorsRegistry
    if not reg then
        local actors = PsychopatzCore and PsychopatzCore.Actors or nil
        reg = actors and actors.DefaultRegistry or nil
    end
    local pncReg = rawget(_G, "PNC") and PNC.Registry or nil
    local living = 0
    for i = 1, total do
        local aid = ids[i]
        local alive = true
        if reg and type(reg.Get) == "function" then
            local rec = reg:Get(aid)
            if type(rec) == "table" and (rec.alive == false or rec.status == "DEAD" or rec.status == "RETIRED") then
                alive = false
            end
        end
        if alive and pncReg and type(pncReg.Get) == "function" then
            local prec = pncReg.Get(aid)
            if type(prec) == "table" and prec.alive == false then alive = false end
        end
        if alive then living = living + 1 end
    end
    return living, total
end

local function isHostileToTarget(group, targetEntity)
    if type(group) ~= "table" or group.status == "COLLAPSED" or group.status == "DISBANDED" then
        return false
    end
    local gf = group.factionID or group.factionId
    local tf = type(targetEntity) == "table" and (targetEntity.factionID or targetEntity.factionId) or nil
    if gf and tf and tostring(gf) == tostring(tf) then return false end
    if Diplomacy.IsLooterType(group.groupType) then return true end
    local _, isHostile = Diplomacy.EvaluateEncounterStance(
        group,
        { type = "SETTLEMENT", factionId = tf },
        0
    )
    return isHostile == true
end

local function isCaravanGroup(group)
    if type(group) ~= "table" or group.status == "COLLAPSED" or group.status == "DISBANDED" then
        return false
    end
    local gt = string.upper(tostring(group.groupType or ""))
    return gt == "TRADER" or gt == "CARAVAN"
end

function Binding.ComputeAnchor(spec, entity, target)
    local ex, ey, ez = entityCoords(entity, nil)
    local tx, ty, tz = entityCoords(target and target.entity, target)
    local mode = tostring((type(spec) == "table" and spec.anchorMode) or "approach_corridor")
    if mode == "entity" and ex and ey then
        return math.floor(ex + 0.5), math.floor(ey + 0.5), ez
    end
    if ex and ey and tx and ty then
        -- Place roadblock / staging anchor 35% of the way from target toward hostile group
        local ax = tx + (ex - tx) * 0.35
        local ay = ty + (ey - ty) * 0.35
        return math.floor(ax + 0.5), math.floor(ay + 0.5), tz
    end
    if ex and ey then return math.floor(ex + 0.5), math.floor(ey + 0.5), ez end
    if tx and ty then return math.floor(tx + 0.5), math.floor(ty + 0.5), tz end
    return nil, nil, 0
end

-- Finds the nearest qualifying real SurvivorWorld entity for `spec`.
function Binding.FindCandidate(spec, target, opts)
    if type(spec) ~= "table" then return nil, "binding_spec_required" end
    opts = type(opts) == "table" and opts or {}
    local kind = tostring(spec.kind or "")
    if not Binding.VALID_KINDS[kind] then return nil, "invalid_binding_kind" end

    if type(opts.boundEntity) == "table" then
        local ent = opts.boundEntity
        local living, total = Binding.CountLivingMembers(ent, opts.actorsRegistry)
        local ax, ay, az = Binding.ComputeAnchor(spec, ent, target)
        return {
            kind = kind, entity = ent, id = tostring(ent.id or ""),
            factionID = ent.factionID or ent.factionId,
            label = tostring(ent.name or ent.groupType or ent.id or kind),
            memberActorIDs = ent.memberActorIDs or ent.memberIds or {},
            livingMembers = living, totalMembers = total,
            distance = 0, x = ax, y = ay, z = az,
        }, "explicit_bound"
    end

    local world = getWorld(opts)
    local snap = world and type(world.snapshot) == "table" and world.snapshot or nil
    if not snap then return nil, "survivor_world_unavailable" end

    local tx, ty = entityCoords(target and target.entity, target)
    local maxDist = math.max(50, tonumber(spec.maxDistance) or 550)
    local minLiving = math.max(1, math.floor(tonumber(spec.minLivingMembers) or 2))

    if kind == "hostile_group" or kind == "caravan_group" then
        local groups = type(snap.groups) == "table" and snap.groups or {}
        local ids = {}
        for gid in pairs(groups) do ids[#ids + 1] = tostring(gid) end
        if #ids == 0 then return nil, "no_matching_" .. kind end
        if #ids > 1 then PC_Util.sort(ids, PC_Util.compareStringAsc) end

        local best, bestDist = nil, maxDist + 1
        for i = 1, #ids do
            local g = groups[ids[i]]
            local okKind = (kind == "hostile_group") and isHostileToTarget(g, target and target.entity)
                or isCaravanGroup(g)
            if okKind then
                local living, total = Binding.CountLivingMembers(g, opts.actorsRegistry)
                if living >= minLiving then
                    local gx, gy = entityCoords(g, nil)
                    local d = (tx and ty and gx and gy) and dist2D(tx, ty, gx, gy) or 0
                    if d <= maxDist and d < bestDist then
                        bestDist = d
                        best = {
                            kind = kind, entity = g, id = tostring(g.id or ids[i]),
                            factionID = g.factionID or g.factionId,
                            label = tostring(g.name or (tostring(g.groupType or "Raiders") .. " (" .. tostring(g.id or ids[i]) .. ")")),
                            memberActorIDs = g.memberActorIDs or g.memberIds or {},
                            livingMembers = living, totalMembers = total,
                            distance = math.floor(d + 0.5),
                        }
                    end
                end
            end
        end
        if not best then return nil, "no_matching_" .. kind end
        best.x, best.y, best.z = Binding.ComputeAnchor(spec, best.entity, target)
        return best, "bound"
    end

    if kind == "neighbor_settlement" then
        local res = Binding.ResolveTargetScope("nearest_friendly_settlement", {
            scope = "settlement", scopeID = target and target.scopeID,
            metadata = { x = tx, y = ty },
        }, opts)
        if not res then return nil, "no_neighbor_settlement" end
        return {
            kind = kind, entity = res.entity, id = res.scopeID,
            label = res.scopeLabel, distance = res.distance or 0,
            x = res.x, y = res.y, z = 0,
        }, "bound"
    end
    return nil, "unsupported_binding_kind"
end

-- Checks if a bound world entity has been eliminated or driven away.
function Binding.EvaluateBoundStatus(ev, def, opts)
    local meta = type(ev) == "table" and type(ev.metadata) == "table" and ev.metadata or nil
    local wb = type(def) == "table" and type(def.worldBinding) == "table" and def.worldBinding or nil
    if not meta or not wb or not meta.boundEntityID then return nil, nil end
    local resRule = type(wb.resolveWhen) == "table" and wb.resolveWhen or nil
    if not resRule then return nil, nil end

    local world = getWorld(opts)
    local snap = world and type(world.snapshot) == "table" and world.snapshot or nil
    if not snap then return nil, nil end

    if meta.boundEntityKind == "hostile_group" or meta.boundEntityKind == "caravan_group" then
        local group = type(snap.groups) == "table" and snap.groups[meta.boundEntityID] or nil
        if not group or group.status == "COLLAPSED" or group.status == "DISBANDED" then
            return "resolved_success", "bound_group_eliminated"
        end
        local living, total = Binding.CountLivingMembers(group, opts and opts.actorsRegistry)
        local origCount = math.max(total, tonumber(meta.boundMemberCount) or total, 1)
        local casualtyRatio = 1.0 - (living / origCount)
        if resRule.casualtyRatio and casualtyRatio >= tonumber(resRule.casualtyRatio) then
            return "resolved_success", "bound_group_casualties"
        end
        if resRule.distanceGt then
            local gx, gy = entityCoords(group, nil)
            local comm = type(snap.communities) == "table" and snap.communities[ev.scopeID] or nil
            local tx, ty = entityCoords(comm, meta)
            if gx and gy and tx and ty and dist2D(tx, ty, gx, gy) > tonumber(resRule.distanceGt) then
                return "resolved_success", "bound_group_routed"
            end
        end
    end
    return nil, nil
end

-- Resolves 1-hop target scopes for chain follow-ups & escalations.
function Binding.ResolveTargetScope(targetScope, ev, opts)
    targetScope = tostring(targetScope or "same")
    local meta = type(ev) == "table" and type(ev.metadata) == "table" and ev.metadata or {}
    if targetScope == "same" then
        return { scope = ev.scope, scopeID = ev.scopeID, scopeLabel = meta.scopeLabel, x = meta.x, y = meta.y }
    end
    if targetScope == "parent_region" then
        local rid = meta.regionID or "knox_region"
        return { scope = "region", scopeID = tostring(rid), scopeLabel = tostring(rid) }
    end

    local world = getWorld(opts)
    local snap = world and type(world.snapshot) == "table" and world.snapshot or nil
    local comms = snap and type(snap.communities) == "table" and snap.communities or nil
    if not comms then return nil end

    local originComm = comms[ev.scopeID]
    local ox, oy = entityCoords(originComm, meta)
    local ids = {}
    for cid in pairs(comms) do ids[#ids + 1] = tostring(cid) end
    PC_Util.sort(ids, PC_Util.compareStringAsc)

    local best, bestDist = nil, math.huge
    for i = 1, #ids do
        local cid = ids[i]
        local c = comms[cid]
        if cid ~= tostring(ev.scopeID) and type(c) == "table" and c.status ~= "COLLAPSED" then
            local okPlayer = (targetScope ~= "nearest_unfortified_settlement") or (not SettlementOps.IsPlayerOwned(c))
            local okFort = (targetScope ~= "nearest_unfortified_settlement") or ((tonumber(c.fortificationLevel) or 0) < 0.35)
            if okPlayer and okFort then
                local cx, cy = entityCoords(c, nil)
                local d = (ox and oy and cx and cy) and dist2D(ox, oy, cx, cy) or 0
                if d < bestDist then
                    bestDist = d
                    best = {
                        scope = "settlement", scopeID = cid, entity = c,
                        scopeLabel = tostring(c.name or cid),
                        x = cx, y = cy, distance = math.floor(d + 0.5),
                    }
                end
            end
        end
    end
    return best
end

function Binding.MirrorSpatialStart(ev, def, target, nowHours, bound)
    if type(def.spatial) ~= "table" then return nil end
    local x = tonumber((bound and bound.x) or target.x or (target.entity and target.entity.home and target.entity.home.x))
    local y = tonumber((bound and bound.y) or target.y or (target.entity and target.entity.home and target.entity.home.y))
    if x == nil or y == nil then return nil end
    local spID = "we_sp:" .. tostring(ev.eventID)
    local pres = Archetypes.ResolvePresentation(def, { scopeLabel = tostring(target.scopeLabel or ev.scopeID) })
    SpatialEvents.Publish({
        id = spID, kind = tostring(def.spatial.materializerKind or string.upper(def.id)),
        ownerMod = def.sourceMod or "PsychopatzCore",
        x = x, y = y, z = tonumber(target.z) or 0,
        radius = tonumber(def.spatial.radius) or 55, severity = def.severity or 0.5,
        ttlHours = math.max(1, (tonumber(ev.endsAt) or (nowHours + 24)) - nowHours),
        summary = pres.headline,
        tags = { world_event = true, [def.id] = true, map_event_type = def.spatial.mapEventType },
        payload = {
            scopedEventID = ev.eventID, archetypeID = def.id, mapEventType = def.spatial.mapEventType,
            hostileGroupID = bound and bound.kind == "hostile_group" and bound.id or nil,
            boundEntityID = bound and bound.id or nil, boundEntityKind = bound and bound.kind or nil,
            memberActorIDs = bound and bound.memberActorIDs or nil,
        },
    }, nowHours)
    return spID
end

return Binding
