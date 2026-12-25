-- Retention/purge explanations, diagnostics, load reconciliation, and budgeted ticking for PsychopatzActorGC.
local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local Lifecycle = require "PsychopatzCore/Actors/PsychopatzActorLifecycle"
local Social = require "PsychopatzCore/Actors/PsychopatzSocial"
local Json = require "PsychopatzCore/Serialization/PsychopatzJson"

return function(GC, Internal)
    local finiteNumber = Internal.finiteNumber
    local countMapKeys = Internal.countMapKeys
    local sortedKeys = Internal.sortedKeys
    local snapshotProviders = Internal.snapshotProviders
    local ensureState = Internal.ensureState
    local collectFromProvider = Internal.collectFromProvider
    local checkActiveOwnership = Internal.checkActiveOwnership

    function GC.ExplainRetention(registry, ref, options)
        if type(registry) ~= "table" then return nil, "actor_registry_required" end
        options = type(options) == "table" and options or {}
        local now = math.max(0, finiteNumber(options.now, 0))

        local resolved, resolveErr = Lifecycle.ResolveRef(registry, ref)
        if not resolved then return nil, resolveErr end

        local providers, snapErr, badID = snapshotProviders(options.providers)
        local strongMap, weakMap, failed = {}, {}, {}
        if not providers then
            failed[#failed + 1] = { providerID = badID or "unknown", reason = snapErr }
            providers = {}
        else
            local ctx = {
                registry = registry,
                now = now,
                readOnly = true,
                survivorWorld = options.survivorWorld,
                worldKnowledge = options.worldKnowledge,
            }
            for _, provider in ipairs(providers) do
                local ok, err = collectFromProvider(
                    registry, provider, ctx, strongMap, weakMap
                )
                if not ok then
                    failed[#failed + 1] = {
                        providerID = provider.id,
                        reason = tostring(err),
                    }
                end
            end
        end

        local canonicalRef = resolved.canonicalRef
        local ts = resolved.tombstone
        local graceRemainingHours = 0
        if ts then
            local graceLimit = math.max(
                tonumber(ts.graceUntil) or tonumber(ts.retiredAt) or 0,
                tonumber(ts.minPurgeAt) or 0
            )
            graceRemainingHours = math.max(0, graceLimit - now)
        end

        local ownerCtx = {
            registry = registry,
            now = now,
            readOnly = true,
            tombstone = ts and Util.clone(ts) or nil,
            survivorWorld = options.survivorWorld,
            worldKnowledge = options.worldKnowledge,
        }
        local activeOwnershipReasons = checkActiveOwnership(
            registry, canonicalRef, providers, ownerCtx
        )
        local strongRoots = strongMap[canonicalRef] or {}
        local weakRoots = weakMap[canonicalRef] or {}

        local retained = resolved.status == Lifecycle.STATUS_LIVE
            or #strongRoots > 0
            or #activeOwnershipReasons > 0
            or (ts ~= nil and graceRemainingHours > 0)
            or #failed > 0

        return {
            ref = tostring(ref),
            canonicalRef = canonicalRef,
            status = resolved.status,
            hasTombstone = ts ~= nil,
            retained = retained,
            graceRemainingHours = graceRemainingHours,
            activeOwnershipReasons = activeOwnershipReasons,
            strongRoots = strongRoots,
            weakRoots = weakRoots,
            failedProviders = failed,
            wouldPurgeNow = resolved.status == Lifecycle.STATUS_RETIRED
                and ts ~= nil
                and not retained,
        }
    end

    function GC.ExplainPurge(registry, ref, options)
        if type(registry) ~= "table" then return nil, "actor_registry_required" end
        local norm = Lifecycle.NormalizeRef(ref)
        if not norm then return nil, "actor_reference_required" end

        local state = ensureState(registry)
        local recorded = state.purgeHistoryByRef[norm]
        if not recorded then
            local resolved = Lifecycle.ResolveRef(registry, norm)
            if resolved and state.purgeHistoryByRef[resolved.canonicalRef] then
                recorded = state.purgeHistoryByRef[resolved.canonicalRef]
            end
        end
        if recorded then
            return Util.clone(recorded)
        end

        local ret, err = GC.ExplainRetention(registry, ref, options)
        if not ret then return nil, err end

        local blocking = {}
        if ret.status == Lifecycle.STATUS_LIVE then
            blocking[#blocking + 1] = "actor_is_live"
        elseif not ret.hasTombstone then
            blocking[#blocking + 1] = "no_tombstone"
        end
        if ret.graceRemainingHours > 0 then
            blocking[#blocking + 1] = "grace_period_active"
        end
        for _, root in ipairs(ret.strongRoots) do
            blocking[#blocking + 1] = "strong_root:" .. root.providerID .. ":" .. root.reason
        end
        for _, ownerReason in ipairs(ret.activeOwnershipReasons) do
            blocking[#blocking + 1] = "active_owner:" .. ownerReason
        end
        for _, fail in ipairs(ret.failedProviders) do
            blocking[#blocking + 1] = "provider_failed:" .. fail.providerID .. ":" .. fail.reason
        end

        return {
            purged = false,
            ref = ret.canonicalRef,
            status = ret.status,
            eligible = ret.wouldPurgeNow,
            blockingReasons = blocking,
            strongRoots = ret.strongRoots,
            weakRoots = ret.weakRoots,
            graceRemainingHours = ret.graceRemainingHours,
            activeOwnershipReasons = ret.activeOwnershipReasons,
        }
    end

    function GC.GetDiagnostics(registry, options)
        if type(registry) ~= "table" then return nil, "actor_registry_required" end
        options = type(options) == "table" and options or {}
        local now = math.max(0, finiteNumber(options.now, 0))
        local state = ensureState(registry)

        local oldestAge = 0
        local tombstoneList = {}
        for _, ref in ipairs(sortedKeys(registry.tombstones)) do
            local ts = registry.tombstones[ref]
            tombstoneList[#tombstoneList + 1] = ts
            local age = math.max(0, now - (tonumber(ts.retiredAt) or 0))
            if age > oldestAge then oldestAge = age end
        end

        local tombstoneBytes = 0
        if #tombstoneList > 0 then
            local encoded = Json.Encode(tombstoneList)
            tombstoneBytes = type(encoded) == "string" and #encoded or 0
        end

        local orphanedAliases = 0
        for _, targetRef in pairs(registry.tombstoneAliases or {}) do
            if not registry.tombstones or not registry.tombstones[targetRef] then
                orphanedAliases = orphanedAliases + 1
            end
        end

        local providerCounts = {}
        local strongMap, weakMap = {}, {}
        local providers = snapshotProviders(options.providers)
        if providers then
            local ctx = {
                registry = registry,
                now = now,
                readOnly = true,
                survivorWorld = options.survivorWorld,
                worldKnowledge = options.worldKnowledge,
            }
            for _, provider in ipairs(providers) do
                local pStrong, pWeak = {}, {}
                local ok = collectFromProvider(registry, provider, ctx, pStrong, pWeak)
                providerCounts[provider.id] = {
                    ok = ok == true,
                    strong = countMapKeys(pStrong),
                    weak = countMapKeys(pWeak),
                }
                for k, v in pairs(pStrong) do strongMap[k] = v end
                for k, v in pairs(pWeak) do weakMap[k] = v end
            end
        end

        local memoryCountsByClass = { ANCHOR = 0, LONG = 0, SHORT = 0, total = 0 }
        local edgeCounts = { total = 0, historical = 0, historicalPinned = 0 }
        for _, actorID in ipairs(sortedKeys(registry.records)) do
            local actor = registry.records[actorID]
            local social = type(actor) == "table" and actor.social or nil
            if type(social) == "table" then
                local stats = Social.GetActorMemoryStats(social)
                if stats and type(stats.byClass) == "table" then
                    memoryCountsByClass.ANCHOR = memoryCountsByClass.ANCHOR + (stats.byClass.ANCHOR or 0)
                    memoryCountsByClass.LONG = memoryCountsByClass.LONG + (stats.byClass.LONG or 0)
                    memoryCountsByClass.SHORT = memoryCountsByClass.SHORT + (stats.byClass.SHORT or 0)
                    memoryCountsByClass.total = memoryCountsByClass.total + (stats.total or 0)
                end
                for _, rel in pairs(social.relationships or {}) do
                    if type(rel) == "table" then
                        edgeCounts.total = edgeCounts.total + 1
                        if rel.historical == true then
                            edgeCounts.historical = edgeCounts.historical + 1
                        end
                        if rel.historicalPin == true then
                            edgeCounts.historicalPinned = edgeCounts.historicalPinned + 1
                        end
                    end
                end
            end
        end

        local socialQueryMod = PsychopatzCore and PsychopatzCore.Actors
            and PsychopatzCore.Actors.SocialQuery or nil
        local interactionQuery = socialQueryMod
            and type(socialQueryMod.GetDiagnostics) == "function"
            and socialQueryMod.GetDiagnostics() or nil

        return {
            generation = math.max(
                state.generation,
                Util.integer(registry.gcMeta and registry.gcMeta.generation, 0)
            ),
            phase = state.phase,
            cursor = state.phase == "marking" and state.providerCursor
                or (state.phase == "sweeping" and state.sweepCursor or 0),
            liveActors = countMapKeys(registry.records),
            tombstones = #tombstoneList,
            oldestTombstoneAgeHours = oldestAge,
            tombstoneBytesEstimate = tombstoneBytes,
            providerCount = countMapKeys(GC.Providers),
            providerCounts = providerCounts,
            orphanedAliasCount = orphanedAliases,
            memoryCountsByClass = memoryCountsByClass,
            edgeCounts = edgeCounts,
            interactionQuery = interactionQuery,
        }
    end

    function GC.ReconcileOnLoad(registry, options)
        local allowed, authErr = Lifecycle.RequireServerAuthority(options)
        if not allowed then return nil, authErr end
        if type(registry) ~= "table" then return nil, "actor_registry_required" end
        options = type(options) == "table" and options or {}

        local repairedConflicts = 0
        if type(registry.tombstones) == "table"
            and type(registry.records) == "table"
        then
            for _, ref in ipairs(sortedKeys(registry.tombstones)) do
                if registry.records[ref] ~= nil then
                    registry.tombstones[ref] = nil
                    repairedConflicts = repairedConflicts + 1
                end
            end
        end

        local aliases, ambiguous =
            Lifecycle.RebuildTombstoneIndex(registry.tombstones)
        registry.tombstoneAliases = aliases
        registry.tombstoneAmbiguousAliases = ambiguous

        local state = ensureState(registry)
        state.phase = "idle"

        local stepResult = nil
        if countMapKeys(registry.tombstones) > 0 then
            stepResult = GC.Step(registry, {
                authority = "server",
                budget = options.budget or GC.DEFAULT_SLICE_BUDGET,
                now = options.now or 0,
                survivorWorld = options.survivorWorld,
                worldKnowledge = options.worldKnowledge,
                providers = options.providers,
            })
        end

        return {
            ok = true,
            repairedConflicts = repairedConflicts,
            stepResult = stepResult,
        }
    end

    function GC.TickBudgeted(registry, options)
        local allowed, authErr = Lifecycle.RequireServerAuthority(options)
        if not allowed then return nil, authErr end
        if type(registry) ~= "table" then return nil, "actor_registry_required" end
        local state = ensureState(registry)
        local count = countMapKeys(registry.tombstones)
        if state.phase == "idle" and count < GC.TOMBSTONE_THRESHOLD then
            return { ok = true, skipped = true, reason = "below_threshold" }
        end
        return GC.Step(registry, options)
    end
end
