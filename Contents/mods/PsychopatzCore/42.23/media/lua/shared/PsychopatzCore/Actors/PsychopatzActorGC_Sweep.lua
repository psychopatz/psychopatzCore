-- Mark-and-sweep execution engine (Step, RunFull, provider collection) for PsychopatzActorGC.
local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local Lifecycle = require "PsychopatzCore/Actors/PsychopatzActorLifecycle"

return function(GC, Internal)
    local safeID = Internal.safeID
    local finiteNumber = Internal.finiteNumber
    local countMapKeys = Internal.countMapKeys
    local sortedKeys = Internal.sortedKeys
    local snapshotProviders = Internal.snapshotProviders
    local ensureState = Internal.ensureState

    local function recordPurgeExplanation(state, entry)
        local list = state.purgeExplanations
        local byRef = state.purgeHistoryByRef
        list[#list + 1] = entry
        byRef[entry.ref] = entry
        while #list > GC.MAX_PURGE_EXPLANATIONS do
            local dropped = table.remove(list, 1)
            if dropped and byRef[dropped.ref] == dropped then
                byRef[dropped.ref] = nil
            end
        end
    end

    local function collectFromProvider(registry, provider, context, strongOut, weakOut)
        local emittedCount = 0
        local collectorFailed = nil

        local function makeEmitter(kind, targetMap)
            return function(rawRef, reason, detail)
                if collectorFailed then return end
                emittedCount = emittedCount + 1
                if emittedCount > provider.maxRefs then
                    collectorFailed = "provider_ref_limit_exceeded"
                    return
                end
                if type(rawRef) ~= "string" or rawRef == ""
                    or #rawRef > Lifecycle.MAX_REF_LENGTH
                    or string.find(rawRef, "[%c]")
                then
                    collectorFailed = "provider_malformed_ref"
                    return
                end
                local resolved, resolveErr = Lifecycle.ResolveRef(registry, rawRef)
                if not resolved then
                    collectorFailed = resolveErr or "provider_ref_resolve_failed"
                    return
                end
                local key = resolved.canonicalRef
                targetMap[key] = targetMap[key] or {}
                local list = targetMap[key]
                list[#list + 1] = {
                    providerID = provider.id,
                    owner = provider.owner,
                    strength = kind,
                    reason = safeID(reason, 64) or (kind == "STRONG" and "strong_root" or "weak_root"),
                    rawRef = rawRef,
                    detail = detail ~= nil and Util.clone(detail) or nil,
                }
            end
        end

        -- External/adopter GC provider boundary: fail closed on exception or false.
        local okStrong, resStrong, errStrong = pcall(
            provider.CollectStrongRefs,
            context,
            makeEmitter("STRONG", strongOut)
        )
        if not okStrong then
            return false, "provider_exception:" .. tostring(resStrong)
        end
        if resStrong == false then
            return false, tostring(errStrong or "provider_failed")
        end
        if collectorFailed then
            return false, collectorFailed
        end

        if type(provider.CollectWeakRefs) == "function" then
            -- External/adopter GC provider weak-ref boundary: fail closed on error.
            local okWeak, resWeak, errWeak = pcall(
                provider.CollectWeakRefs,
                context,
                makeEmitter("WEAK", weakOut)
            )
            if not okWeak then
                return false, "provider_weak_exception:" .. tostring(resWeak)
            end
            if resWeak == false then
                return false, tostring(errWeak or "provider_weak_failed")
            end
            if collectorFailed then
                return false, collectorFailed
            end
        end

        return true, emittedCount
    end

    local function checkActiveOwnership(registry, ref, providers, context)
        local reasons = {}
        if registry.records and registry.records[ref] ~= nil then
            reasons[#reasons + 1] = "live_actor_record"
        end
        for _, provider in ipairs(providers) do
            if type(provider.IsOwnedActive) == "function" then
                -- External/adopter GC active-ownership boundary: fail closed.
                local ok, owned, reason = pcall(provider.IsOwnedActive, ref, context)
                if not ok then
                    reasons[#reasons + 1] = provider.id .. ":ownership_check_error"
                elseif owned == true then
                    reasons[#reasons + 1] = provider.id .. ":" .. tostring(reason or "active_owner")
                end
            end
        end
        return reasons
    end

    Internal.collectFromProvider = collectFromProvider
    Internal.checkActiveOwnership = checkActiveOwnership

    function GC.Step(registry, options)
        local allowed, authErr = Lifecycle.RequireServerAuthority(options)
        if not allowed then return nil, authErr end
        if type(registry) ~= "table" then return nil, "actor_registry_required" end
        options = type(options) == "table" and options or {}

        local state = ensureState(registry)
        local budget = math.max(1, Util.integer(options.budget, GC.DEFAULT_SLICE_BUDGET))
        local now = math.max(0, finiteNumber(options.now, 0))

        if state.phase == "idle" then
            local ordered, snapErr, badID = snapshotProviders(options.providers)
            if not ordered then
                return {
                    ok = false,
                    completed = true,
                    aborted = true,
                    generation = state.generation,
                    failedProviders = { { providerID = badID or "unknown", reason = snapErr } },
                    purgedCount = 0,
                }
            end
            state.generation = math.max(0,
                Util.integer(registry.gcMeta and registry.gcMeta.generation, 0)) + 1
            state.phase = "marking"
            state.providers = ordered
            state.providerCursor = 1
            state.markedStrong = {}
            state.markedWeak = {}
            state.failedProviders = {}
            state.tombstoneSnapshot = {}
            state.sweepCursor = 1
            state.purgedRefs = {}
            state.retainedCount = 0
            state.skippedGraceCount = 0
            state.activeOwnershipBlocked = 0
            state.purgeFailedRefs = {}
            state.contextSnapshot = {
                survivorWorld = options.survivorWorld,
                worldKnowledge = options.worldKnowledge,
            }
        end

        local workUsed = 0
        local ctxBase = {
            registry = registry,
            now = now,
            generation = state.generation,
            survivorWorld = options.survivorWorld ~= nil
                and options.survivorWorld or state.contextSnapshot.survivorWorld,
            worldKnowledge = options.worldKnowledge ~= nil
                and options.worldKnowledge or state.contextSnapshot.worldKnowledge,
        }

        if state.phase == "marking" then
            while state.providerCursor <= #state.providers and workUsed < budget do
                local provider = state.providers[state.providerCursor]
                local ok, countOrErr = collectFromProvider(
                    registry,
                    provider,
                    ctxBase,
                    state.markedStrong,
                    state.markedWeak
                )
                if not ok then
                    state.failedProviders[#state.failedProviders + 1] = {
                        providerID = provider.id,
                        reason = tostring(countOrErr),
                    }
                end
                state.providerCursor = state.providerCursor + 1
                workUsed = workUsed + 1
            end

            if state.providerCursor > #state.providers then
                if #state.failedProviders > 0 then
                    local failed = Util.clone(state.failedProviders)
                    local failedGen = state.generation
                    state.phase = "idle"
                    return {
                        ok = false,
                        completed = true,
                        aborted = true,
                        generation = failedGen,
                        failedProviders = failed,
                        purgedCount = 0,
                        purgedRefs = {},
                    }
                end
                state.tombstoneSnapshot = sortedKeys(registry.tombstones)
                state.sweepCursor = 1
                state.phase = "sweeping"
            else
                return {
                    ok = true,
                    completed = false,
                    aborted = false,
                    phase = state.phase,
                    generation = state.generation,
                    providerCursor = state.providerCursor,
                    providerTotal = #state.providers,
                }
            end
        end

        if state.phase == "sweeping" then
            while state.sweepCursor <= #state.tombstoneSnapshot and workUsed < budget do
                local ref = state.tombstoneSnapshot[state.sweepCursor]
                state.sweepCursor = state.sweepCursor + 1
                workUsed = workUsed + 1

                local ts = registry.tombstones and registry.tombstones[ref] or nil
                if ts ~= nil then
                    if state.markedStrong[ref] ~= nil then
                        state.retainedCount = state.retainedCount + 1
                    else
                        local graceLimit = math.max(
                            tonumber(ts.graceUntil) or tonumber(ts.retiredAt) or 0,
                            tonumber(ts.minPurgeAt) or 0
                        )
                        if options.ignoreGrace ~= true and now < graceLimit then
                            state.skippedGraceCount = state.skippedGraceCount + 1
                        else
                            local ownerCtx = {
                                registry = registry,
                                now = now,
                                generation = state.generation,
                                tombstone = Util.clone(ts),
                                survivorWorld = ctxBase.survivorWorld,
                                worldKnowledge = ctxBase.worldKnowledge,
                            }
                            local activeReasons = checkActiveOwnership(
                                registry,
                                ref,
                                state.providers,
                                ownerCtx
                            )
                            if #activeReasons > 0 then
                                state.activeOwnershipBlocked =
                                    state.activeOwnershipBlocked + 1
                            else
                                local prePurgeOk = true
                                local prePurgeErr = nil
                                local prePurgeProvider = nil
                                local weakCompacted = 0
                                for _, provider in ipairs(state.providers) do
                                    if type(provider.OnBeforePurge) == "function" then
                                        -- External/adopter GC pre-purge boundary: abort purging this ref on error.
                                        local ok, res, extra = pcall(
                                            provider.OnBeforePurge,
                                            ref,
                                            ownerCtx
                                        )
                                        if not ok then
                                            prePurgeOk = false
                                            prePurgeProvider = provider.id
                                            prePurgeErr = "on_before_purge_exception:" .. tostring(res)
                                            break
                                        elseif res == false then
                                            prePurgeOk = false
                                            prePurgeProvider = provider.id
                                            prePurgeErr = tostring(extra or "on_before_purge_failed")
                                            break
                                        elseif type(extra) == "number" then
                                            weakCompacted = weakCompacted + extra
                                        end
                                    end
                                end

                                if not prePurgeOk then
                                    state.purgeFailedRefs[#state.purgeFailedRefs + 1] = {
                                        ref = ref,
                                        providerID = prePurgeProvider,
                                        reason = prePurgeErr,
                                    }
                                else
                                    local purged, purgeErr = Lifecycle.PurgeTombstone(
                                        registry,
                                        ref,
                                        {
                                            authority = "server",
                                            reason = "gc_sweep",
                                            now = now,
                                            expectedLifecycleRevision = ts.rev,
                                        }
                                    )
                                    if purged then
                                        state.purgedRefs[#state.purgedRefs + 1] = ref
                                        recordPurgeExplanation(state, {
                                            purged = true,
                                            ref = ref,
                                            generation = state.generation,
                                            purgedAt = now,
                                            retiredAt = ts.retiredAt,
                                            graceUntil = ts.graceUntil,
                                            weakRefsCompacted = weakCompacted,
                                            weakRootsBeforePurge = Util.clone(
                                                state.markedWeak[ref] or {}
                                            ),
                                        })
                                    else
                                        state.purgeFailedRefs[#state.purgeFailedRefs + 1] = {
                                            ref = ref,
                                            providerID = "PsychopatzCore.Lifecycle",
                                            reason = tostring(purgeErr),
                                        }
                                    end
                                end
                            end
                        end
                    end
                end
            end

            if state.sweepCursor > #state.tombstoneSnapshot then
                local result = {
                    ok = true,
                    completed = true,
                    aborted = false,
                    generation = state.generation,
                    purgedCount = #state.purgedRefs,
                    purgedRefs = Util.clone(state.purgedRefs),
                    retainedCount = state.retainedCount,
                    skippedGraceCount = state.skippedGraceCount,
                    activeOwnershipBlocked = state.activeOwnershipBlocked,
                    purgeFailedRefs = Util.clone(state.purgeFailedRefs),
                    markedStrongCount = countMapKeys(state.markedStrong),
                    markedWeakCount = countMapKeys(state.markedWeak),
                }
                registry.gcMeta = {
                    generation = state.generation,
                    lastSweepAt = now,
                }
                state.phase = "idle"
                return result
            end

            return {
                ok = true,
                completed = false,
                aborted = false,
                phase = state.phase,
                generation = state.generation,
                cursor = state.sweepCursor,
                total = #state.tombstoneSnapshot,
                purgedSoFar = #state.purgedRefs,
            }
        end

        state.phase = "idle"
        return {
            ok = false,
            completed = true,
            aborted = true,
            generation = state.generation,
            purgedCount = 0,
        }
    end

    function GC.RunFull(registry, options)
        local allowed, authErr = Lifecycle.RequireServerAuthority(options)
        if not allowed then return nil, authErr end
        local stepOptions = {}
        if type(options) == "table" then
            for key, value in pairs(options) do
                stepOptions[key] = value
            end
        end
        stepOptions.budget = stepOptions.budget or GC.DEFAULT_SLICE_BUDGET

        local lastResult = nil
        for _ = 1, GC.MAX_RUN_FULL_STEPS do
            local res, err = GC.Step(registry, stepOptions)
            if not res then return nil, err end
            lastResult = res
            if res.completed == true then
                return res
            end
        end
        return lastResult, "gc_max_steps_exceeded"
    end
end
