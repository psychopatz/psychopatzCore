-- Observation pipeline (Observe) for PsychopatzVanillaEventObserver.
local Role = {}

function Role.attach(Observer)
    local I = Observer.Internal
    local InstanceMethods = I.InstanceMethods
    local Util = I.Util
    local Fact = I.Fact
    local Location = I.Location
    local ScopedWorldEvents = I.ScopedWorldEvents
    local WorldKnowledge = I.WorldKnowledge

    function InstanceMethods:Observe(input, opts)
        self._metrics.observed = self._metrics.observed + 1
        opts = type(opts) == "table" and opts or {}
        if type(input) ~= "table" then
            self._metrics.rejected = self._metrics.rejected + 1
            return nil, "observation_table_required"
        end

        local semanticType = I.safeID(input.semanticType, 64)
        local sourceKind = I.safeID(input.sourceKind, 64) or "vanilla"
        local phase = tostring(input.phase or "instant")
        local retention = tostring(input.retention or "historical")
        local provenance = tostring(input.provenance or "environmental")
        if not semanticType then
            self._metrics.rejected = self._metrics.rejected + 1
            return nil, "observation_semantic_type_required"
        end
        if not Observer.PHASES[phase] then
            self._metrics.rejected = self._metrics.rejected + 1
            return nil, "observation_phase_invalid"
        end
        if not Observer.RETENTION[retention] then
            self._metrics.rejected = self._metrics.rejected + 1
            return nil, "observation_retention_invalid"
        end
        if not Fact.PROVENANCE[provenance] then
            self._metrics.rejected = self._metrics.rejected + 1
            return nil, "observation_provenance_invalid"
        end

        local occurredAt = math.max(0, I.finite(input.occurredAt, 0))
        local observedAt = math.max(occurredAt, I.finite(input.observedAt, occurredAt))
        local isAllowedGlobal = Observer.AUTOMATIC_GLOBAL_SEMANTIC_TYPES[semanticType] == true

        if input.scope == "global" and not isAllowedGlobal then
            self._metrics.rejected = self._metrics.rejected + 1
            return nil, "global_scope_forbidden_for_semantic_type"
        end

        local locRef = nil
        local scope = input.scope and tostring(input.scope) or nil
        local scopeID = I.safeID(input.scopeID)
        local affectedSettlements = {}

        if scope == "global" then
            scopeID = scopeID or "global"
        else
            locRef = input.locationRef
            if type(locRef) ~= "table" and (input.x ~= nil or input.y ~= nil
                or input.settlementID or input.regionID or input.localAreaID or input.factionID)
            then
                local locErr
                locRef, locErr = Location.Resolve(input.x, input.y, input.z, {
                    settlementID = input.settlementID,
                    factionID = input.factionID,
                    regionID = input.regionID,
                    localAreaID = input.localAreaID,
                    zoneID = input.zoneID,
                    label = input.locationLabel,
                    kind = input.locationKind,
                    zonesApi = opts.zonesApi or input.zonesApi,
                    resolveLocation = opts.resolveLocation or input.resolveLocation,
                })
                if not locRef then
                    self._metrics.rejected = self._metrics.rejected + 1
                    return nil, locErr or "location_resolution_failed"
                end
            end

            if scope == nil and type(locRef) == "table" then
                scope, scopeID = Location.ResolveScope(locRef, input.preferredScope)
            elseif scope ~= nil and not scopeID and type(locRef) == "table" then
                local _, resolvedID = Location.ResolveScope(locRef, scope)
                scopeID = resolvedID
            end

            if scope == nil then
                if isAllowedGlobal then
                    scope, scopeID = "global", "global"
                else
                    self._metrics.rejected = self._metrics.rejected + 1
                    return nil, "non_global_scope_required"
                end
            elseif not scopeID then
                self._metrics.rejected = self._metrics.rejected + 1
                return nil, "scope_id_required"
            end
        end

        if type(locRef) == "table" and locRef.settlementID then
            affectedSettlements[1] = locRef.settlementID
        end

        local vanillaSourceID = I.safeText(input.vanillaSourceID or input.sourceID, 64)
        local normalized = {
            schema = Observer.SCHEMA,
            schemaVersion = Observer.SCHEMA_VERSION,
            semanticType = semanticType,
            sourceKind = sourceKind,
            vanillaSourceID = vanillaSourceID,
            phase = phase,
            retention = retention,
            provenance = provenance,
            severity = I.clamp(input.severity, 0, 1, 0.5),
            salience = I.clamp(input.salience, 0, 1, 0.5),
            scope = scope,
            scopeID = scopeID,
            occurredAt = occurredAt,
            observedAt = observedAt,
            locationRef = locRef and Util.clone(locRef) or nil,
            affectedSettlements = affectedSettlements,
        }

        if retention == "ephemeral" then
            self._metrics.ephemeral = self._metrics.ephemeral + 1
            for i = 1, #self._ephemeralListeners do
                self._ephemeralListeners[i].fn(Util.clone(normalized))
            end
            return { ok = true, status = "ephemeral", observation = normalized }
        end

        local fingerprint = I.safeID(input.fingerprint, 128)
        if fingerprint and self._discoveries[fingerprint] == true then
            self._metrics.deduped = self._metrics.deduped + 1
            return {
                ok = true, status = "deduped",
                reason = "discovery_fingerprint_exists", observation = normalized,
            }
        end

        local cooldownHours = I.finite(input.cooldownHours, 0)
        local cooldownKey = I.safeID(input.cooldownKey
            or (semanticType .. ":" .. scopeID .. ":" .. phase), 128)
        if cooldownHours > 0 and cooldownKey then
            local blockedUntil = self._cooldowns[cooldownKey]
            if blockedUntil ~= nil and observedAt < blockedUntil then
                self._metrics.deduped = self._metrics.deduped + 1
                return {
                    ok = true, status = "deduped",
                    reason = "cooldown_active", observation = normalized,
                }
            end
            I.recordBoundedLRU(
                self._cooldowns, self._cooldownOrder,
                cooldownKey, observedAt + cooldownHours, self.maxCooldowns
            )
        end

        if fingerprint then self:MarkDiscoveryFingerprint(fingerprint) end

        local scopedReg = opts.scopedRegistry or ScopedWorldEvents._default
        local wkgPublish = opts.publishFact or WorldKnowledge.Publish
        local eventID = I.safeID(input.eventID) or I.safeID(
            "core:" .. semanticType .. ":" .. scopeID .. ":" .. tostring(math.floor(occurredAt * 100))
        )
        local factID = I.safeID(input.factID) or I.safeID("fact:core:" .. semanticType .. ":"
            .. (scopeID or "global") .. ":" .. (input.factKey or tostring(math.floor(occurredAt * 100))))

        local factResult, factStatus = nil, nil
        if input.publishFact ~= false then
            local factPayload = I.flatPayload(input.payload) or {}
            if vanillaSourceID then factPayload.vanillaSourceID = vanillaSourceID end
            factPayload.semanticType = semanticType
            factPayload.scope = scope
            factPayload.scopeID = scopeID
            if locRef and locRef.label then factPayload.locationLabel = locRef.label end
            if input.phase then factPayload.phase = phase end
            factPayload = I.flatPayload(factPayload) or {}

            local factTTL = I.finite(input.factTTLHours, nil)
            local expiresAt = I.finite(input.factExpiresAt, nil)
            if expiresAt == nil and factTTL ~= nil and factTTL > 0 then
                expiresAt = occurredAt + factTTL
            end

            factResult, factStatus = wkgPublish({
                factID = factID,
                kind = input.factKind or semanticType,
                subject = input.subject or { id = scopeID, kind = scope },
                object = input.object,
                location = Location.ToFactReference(locRef),
                occurredAt = occurredAt,
                observedAt = observedAt,
                severity = normalized.severity,
                retention = retention,
                expiresAt = expiresAt,
                producer = "core:vanilla_event",
                revision = math.max(1, math.floor(I.finite(input.revision, 1))),
                shareable = input.shareable ~= false,
                provenance = input.factProvenance,
                confidence = I.clamp(input.confidence, 0, 1, provenance == "witnessed" and 0.95 or 0.75),
                payload = factPayload,
            }, { now = observedAt })
        end

        local scopedResult, scopedStatus = nil, nil
        if phase == "end" then
            local removed, rmResult = scopedReg:Remove(eventID, {
                reason = input.endReason or "episode_ended",
                nowHours = observedAt,
                notify = opts.notify,
            })
            scopedResult = rmResult
            scopedStatus = removed and "ended" or "not_active"
        elseif input.registerScoped ~= false then
            local duration = I.finite(input.durationHours, nil)
            local endsAt = I.finite(input.endsAt, nil)
            if endsAt == nil and duration ~= nil and duration > 0 then
                endsAt = occurredAt + duration
            end
            local meta = I.flatPayload(input.metadata) or {}
            if vanillaSourceID then meta.vanillaSourceID = vanillaSourceID end
            if locRef and locRef.label then meta.locationLabel = locRef.label end
            meta.semanticType = semanticType
            if factResult and factResult.factID then meta.factID = factResult.factID end

            scopedResult, scopedStatus = scopedReg:Register({
                eventID = eventID,
                eventType = input.scopedEventType or string.gsub(semanticType, "%.", "_"),
                semanticTags = input.semanticTags or { sourceKind, semanticType },
                scope = scope,
                scopeID = scopeID,
                affectedSettlements = affectedSettlements,
                startsAt = occurredAt,
                endsAt = endsAt,
                severity = normalized.severity,
                source = input.source or "PsychopatzCore.VanillaEvents",
                provenance = provenance,
                effects = input.effects,
                metadata = meta,
            }, {
                nowHours = observedAt,
                notify = opts.notify,
                communities = opts.communities,
                resolveSettlements = opts.resolveSettlements,
            })
        end

        self._metrics.registered = self._metrics.registered + 1
        return {
            ok = true,
            status = scopedStatus or factStatus or "observed",
            eventID = eventID,
            factID = factResult and factResult.factID or factID,
            scopedEvent = scopedResult,
            fact = factResult,
            factStatus = factStatus,
            observation = normalized,
        }
    end
end

return Role
