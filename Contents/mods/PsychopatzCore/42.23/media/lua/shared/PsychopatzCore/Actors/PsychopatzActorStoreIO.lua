-- Bucket shard read/write helpers for PsychopatzActorRuntimeStore.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local StoreManager = require "PsychopatzCore/Storage/PsychopatzStoreManager"
local Persistence = require "PsychopatzCore/Actors/PsychopatzActorPersistence"
local DirtyTracker = require "PsychopatzCore/Actors/PsychopatzActorStoreDirty"
local P = require "PsychopatzCore/Storage/PsychopatzBinaryPrimitives"

local StoreIO = {}

local function byActorId(a, b) return tostring(a.actorId) < tostring(b.actorId) end

local function iterateRawRecords(registry, fn)
    if type(registry.GetRecordsMap) == "function" then
        local recs = registry:GetRecordsMap()
        if type(recs) == "table" then
            for _, actor in pairs(recs) do fn(actor) end
            return
        end
    end
    if type(registry.records) == "table" then
        for _, actor in pairs(registry.records) do fn(actor) end
        return
    end
    if type(registry.actors) == "table" then
        for _, actor in pairs(registry.actors) do fn(actor) end
        return
    end
    if type(registry.List) == "function" then
        local list = registry:List()
        for i = 1, #list do fn(list[i]) end
    end
end

function StoreIO.loadActors(storeId, bucketCount, activeBuckets)
    local actors = {}
    for b = 0, bucketCount - 1 do
        if P.band32(activeBuckets, 2 ^ b) ~= 0 then
            local coldList = StoreManager.loadShard(storeId, "cold", b, function(r)
                local count, list = r:readU16(), {}
                for i = 1, count do list[i] = r:readValue() end
                return list
            end)
            local hotMap = StoreManager.loadShard(storeId, "hot", b, function(r)
                local count, map = r:readU16(), {}
                for _ = 1, count do
                    local id = r:readString()
                    map[id] = r:readValue()
                end
                return map
            end)
            if type(coldList) == "table" then
                for i = 1, #coldList do
                    local cold = coldList[i]
                    if type(cold) == "table" and cold.actorId then
                        actors[#actors + 1] = DirtyTracker.mergeColdHot(cold, hotMap and hotMap[cold.actorId] or nil)
                    end
                end
            end
        end
    end
    return actors
end

function StoreIO.saveDirtyBuckets(storeId, metaStoreId, bucketCount, registry, dirty)
    local coldB, hotB, seen = {}, {}, {}
    local activeMask, totalActors, encodeErr = 0, 0, nil
    iterateRawRecords(registry, function(actor)
        if encodeErr then return end
        totalActors = totalActors + 1
        if totalActors > Persistence.MAX_ACTORS then encodeErr = "registry_actor_limit"; return end
        local id = tostring(actor and actor.actorId or "")
        local b = P.bucketIndex(id, bucketCount)
        if not seen[b] then seen[b] = true; activeMask = activeMask + (2 ^ b) end
        if dirty:needsBucket(b) then
            local compact, err = Persistence.EncodeActor(actor)
            if not compact then encodeErr = err; return end
            dirty.stats.actorsEncoded = dirty.stats.actorsEncoded + 1
            local cold, hot = DirtyTracker.splitColdHot(compact)
            if dirty:needsCold(b) then coldB[b] = coldB[b] or {}; coldB[b][#coldB[b] + 1] = cold end
            if dirty:needsHot(b) then hotB[b] = hotB[b] or {}; hotB[b][#hotB[b] + 1] = hot end
        end
    end)
    if encodeErr then return false, encodeErr end

    local skipOpts = { skipIfUnchanged = true }
    for b = 0, bucketCount - 1 do
        if seen[b] and dirty:needsCold(b) and coldB[b] then
            local cList = coldB[b]
            PC_Util.sort(cList, byActorId)
            local okC, errC = StoreManager.commitShard(storeId, "cold", b, function(w)
                local sec = w:beginSection(1, 0)
                sec:writeU16(#cList)
                for i = 1, #cList do sec:writeValue(cList[i]) end
            end, skipOpts)
            if not okC then return false, errC end
            dirty.stats.coldCommits = dirty.stats.coldCommits + 1
        end
        if seen[b] and dirty:needsHot(b) and hotB[b] then
            local hList = hotB[b]
            PC_Util.sort(hList, byActorId)
            local okH, errH = StoreManager.commitShard(storeId, "hot", b, function(w)
                local sec = w:beginSection(1, 0)
                sec:writeU16(#hList)
                for i = 1, #hList do
                    sec:writeString(hList[i].actorId)
                    sec:writeValue(hList[i])
                end
            end, skipOpts)
            if not okH then return false, errH end
            dirty.stats.hotCommits = dirty.stats.hotCommits + 1
        end
    end

    if dirty.full or dirty.meta or activeMask ~= dirty.activeMask then
        local tombstones = {}
        if type(registry.ListTombstones) == "function" then
            tombstones = registry:ListTombstones()
        elseif type(registry.tombstones) == "table" then
            for _, ts in pairs(registry.tombstones) do tombstones[#tombstones + 1] = ts end
        end
        local okM, errM = StoreManager.commitShard(metaStoreId, nil, nil, function(w)
            local sec = w:beginSection(1, 0)
            sec:writeU32(math.max(0, math.floor(tonumber(registry.revision) or 0)))
            sec:writeU32(math.max(0, math.floor(tonumber(registry.lifecycleRevision) or 0)))
            sec:writeU16(activeMask)
            sec:writeValue(registry.gcMeta or nil)
            sec:writeValue(#tombstones > 0 and tombstones or nil)
        end, skipOpts)
        if not okM then return false, errM end
        dirty.stats.metaCommits = dirty.stats.metaCommits + 1
    end
    return true, activeMask
end

return StoreIO
