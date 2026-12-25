-- Built-in SurvivorWorld and WorldKnowledge reference providers for PsychopatzActorGC.
return function(GC, Internal)
    local sortedKeys = Internal.sortedKeys
    local buildMatchSet = Internal.buildMatchSet

    local function resolveSurvivorWorld(ctx)
        if type(ctx) == "table" and ctx.survivorWorld ~= nil then
            return ctx.survivorWorld
        end
        local sw = PsychopatzCore and PsychopatzCore.SurvivorWorld or nil
        return sw and sw.DefaultRegistry or nil
    end

    local function collectSWEntries(sw)
        local sets = {}
        if not sw then return sets end
        if type(sw.snapshot) == "table" then
            sets[#sets + 1] = {
                kind = "faction",
                map = sw.snapshot.factions,
                activeOnly = true,
            }
            sets[#sets + 1] = {
                kind = "community",
                map = sw.snapshot.communities,
                activeOnly = true,
            }
            sets[#sets + 1] = {
                kind = "group",
                map = sw.snapshot.groups,
                activeOnly = false,
            }
            return sets
        end
        if type(sw.ListFactions) == "function" then
            sets[#sets + 1] = {
                kind = "faction",
                list = sw:ListFactions(),
                activeOnly = true,
            }
        end
        if type(sw.ListCommunities) == "function" then
            sets[#sets + 1] = {
                kind = "community",
                list = sw:ListCommunities(),
                activeOnly = true,
            }
        end
        if type(sw.ListGroups) == "function" then
            sets[#sets + 1] = {
                kind = "group",
                list = sw:ListGroups(),
                activeOnly = false,
            }
        end
        return sets
    end

    local function eachSWEntry(set, fn)
        if type(set.map) == "table" then
            for _, key in ipairs(sortedKeys(set.map)) do
                fn(set.map[key])
            end
            return
        end
        for _, entry in ipairs(set.list or {}) do
            fn(entry)
        end
    end

    local function builtinSWStrong(ctx, emit)
        local sw = resolveSurvivorWorld(ctx)
        for _, set in ipairs(collectSWEntries(sw)) do
            eachSWEntry(set, function(entry)
                if type(entry) == "table" then
                    local status = entry.status or "active"
                    local active = (set.activeOnly and status == "active")
                        or (not set.activeOnly and status ~= "destroyed")
                    if active and type(entry.leaderActorID) == "string"
                        and entry.leaderActorID ~= ""
                    then
                        emit(entry.leaderActorID, set.kind .. "_leader", {
                            id = entry.id,
                        })
                    end
                end
            end)
        end
        return true
    end

    local function builtinSWWeak(ctx, emit)
        local sw = resolveSurvivorWorld(ctx)
        for _, set in ipairs(collectSWEntries(sw)) do
            eachSWEntry(set, function(entry)
                if type(entry) == "table"
                    and type(entry.memberActorIDs) == "table"
                then
                    for _, memberID in ipairs(entry.memberActorIDs) do
                        if type(memberID) == "string" and memberID ~= "" then
                            emit(memberID, set.kind .. "_member", { id = entry.id })
                        end
                    end
                end
            end)
        end
        return true
    end

    local function builtinSWOnBeforePurge(ref, ctx)
        local sw = resolveSurvivorWorld(ctx)
        if not sw or type(sw.snapshot) ~= "table" then return true, 0 end
        local matchSet = buildMatchSet(ref, ctx.tombstone)
        local removed = 0
        for _, set in ipairs(collectSWEntries(sw)) do
            eachSWEntry(set, function(entry)
                if type(entry) == "table"
                    and type(entry.memberActorIDs) == "table"
                then
                    local kept = {}
                    local dirty = false
                    for _, memberID in ipairs(entry.memberActorIDs) do
                        if matchSet[memberID] then
                            removed = removed + 1
                            dirty = true
                        else
                            kept[#kept + 1] = memberID
                        end
                    end
                    if dirty then
                        entry.memberActorIDs = kept
                        entry.revision = (tonumber(entry.revision) or 0) + 1
                    end
                end
            end)
        end
        if removed > 0 then
            sw.snapshot.revision = (tonumber(sw.snapshot.revision) or 0) + 1
        end
        return true, removed
    end

    local function resolveWorldKnowledge(ctx)
        if type(ctx) == "table" and ctx.worldKnowledge ~= nil then
            return ctx.worldKnowledge
        end
        return PsychopatzCore and PsychopatzCore.WorldKnowledgeState or nil
    end

    local function builtinWKStrong()
        return true
    end

    local function builtinWKWeak(ctx, emit)
        local wk = resolveWorldKnowledge(ctx)
        if type(wk) ~= "table" or type(wk.byActor) ~= "table" then return true end
        for _, actorID in ipairs(sortedKeys(wk.byActor)) do
            emit(actorID, "world_knowledge_actor_bucket")
            local entry = wk.byActor[actorID]
            if type(entry) == "table" and type(entry.refs) == "table" then
                for _, factID in ipairs(sortedKeys(entry.refs)) do
                    local factRef = entry.refs[factID]
                    if type(factRef) == "table"
                        and type(factRef.sourceActorID) == "string"
                        and factRef.sourceActorID ~= ""
                    then
                        emit(factRef.sourceActorID, "world_knowledge_source", {
                            ownerActor = actorID,
                            factID = factID,
                        })
                    end
                end
            end
        end
        return true
    end

    local function builtinWKOnBeforePurge(ref, ctx)
        local wk = resolveWorldKnowledge(ctx)
        if type(wk) ~= "table" or type(wk.byActor) ~= "table" then
            return true, 0
        end
        local matchSet = buildMatchSet(ref, ctx.tombstone)
        local compacted = 0
        for _, actorID in ipairs(sortedKeys(wk.byActor)) do
            if matchSet[actorID] then
                wk.byActor[actorID] = nil
                compacted = compacted + 1
            else
                local entry = wk.byActor[actorID]
                if type(entry) == "table" and type(entry.refs) == "table" then
                    for _, factID in ipairs(sortedKeys(entry.refs)) do
                        local factRef = entry.refs[factID]
                        if type(factRef) == "table"
                            and type(factRef.sourceActorID) == "string"
                            and matchSet[factRef.sourceActorID]
                        then
                            factRef.sourceActorID = nil
                            factRef.sourceDegraded = true
                            compacted = compacted + 1
                        end
                    end
                end
            end
        end
        return true, compacted
    end

    Internal.builtinSWStrong = builtinSWStrong
    Internal.builtinSWWeak = builtinSWWeak
    Internal.builtinSWOnBeforePurge = builtinSWOnBeforePurge
    Internal.builtinWKStrong = builtinWKStrong
    Internal.builtinWKWeak = builtinWKWeak
    Internal.builtinWKOnBeforePurge = builtinWKOnBeforePurge
end
