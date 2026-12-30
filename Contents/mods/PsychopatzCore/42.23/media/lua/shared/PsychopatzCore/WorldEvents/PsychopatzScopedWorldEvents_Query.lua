-- Query, effect aggregation, listener, and payload serialization for ScopedWorldEvents.
local Role = {}

function Role.attach(ScopedWorldEvents)
    local I = ScopedWorldEvents.Internal
    local Registry = I.Registry
    local PC_Util = I.PC_Util
    local Util = I.Util
    local function compareWorldEventsByStart(a, b)
        if a.startsAt == b.startsAt then return tostring(a.eventID) < tostring(b.eventID) end
        return (a.startsAt or 0) < (b.startsAt or 0)
    end

    local function isEventActiveAt(ev, nowHours)
        if nowHours == nil then return true end
        local t = I.finite(nowHours, nil)
        if t == nil then return true end
        if t < ev.startsAt then return false end
        if ev.endsAt ~= nil and t >= ev.endsAt then return false end
        return true
    end

    function I.dispatchListeners(list, event, meta)
        if not list or #list == 0 then return 0 end
        local snapshot = {}
        for i = 1, #list do snapshot[i] = list[i] end
        local delivered = 0
        for i = 1, #snapshot do
            local sub = snapshot[i]
            if not sub.excludeSource or sub.excludeSource ~= event.source then
                sub.fn(Util.clone(event), meta)
                delivered = delivered + 1
            end
        end
        return delivered
    end

    local function addListener(reg, kind, listener, opts)
        if type(listener) ~= "function" then return nil, "listener_required" end
        opts = type(opts) == "table" and opts or {}
        local list = reg._listeners[kind]
        local owner = opts.owner
        local subID = I.safeID(opts.id)
        for i = 1, #list do
            local existing = list[i]
            if (subID and existing.id == subID)
                or (existing.fn == listener and existing.owner == owner)
            then
                existing.excludeSource = opts.excludeSource
                return existing.token
            end
        end
        if #list >= ScopedWorldEvents.MAX_LISTENERS then
            return nil, "listener_capacity_exceeded"
        end
        reg._nextListenerToken = reg._nextListenerToken + 1
        local token = reg._nextListenerToken
        list[#list + 1] = {
            token = token, id = subID, owner = owner,
            excludeSource = opts.excludeSource, fn = listener,
        }
        return token
    end

    function Registry:QueryActive(opts, nowHours)
        local f = I.normalizeQueryFilter(opts)
        local candidates, seen = {}, {}
        local function collectBucket(bucket)
            if not bucket then return end
            for id in pairs(bucket) do
                if not seen[id] then seen[id] = true; candidates[#candidates + 1] = id end
            end
        end

        if f.globalOnly then
            collectBucket(self._byScopeGlobal)
        elseif f.settlementID then
            collectBucket(self._bySettlement[f.settlementID])
            if f.includeGlobal then collectBucket(self._byScopeGlobal) end
        elseif f.regionID then
            collectBucket(self._byRegion[f.regionID])
            if f.includeGlobal then collectBucket(self._byScopeGlobal) end
        elseif f.factionID then
            collectBucket(self._byFaction[f.factionID])
            if f.includeGlobal then collectBucket(self._byScopeGlobal) end
        elseif f.localAreaID then
            collectBucket(self._byLocalArea[f.localAreaID])
            if f.includeGlobal then collectBucket(self._byScopeGlobal) end
        elseif f.effectTag then
            collectBucket(self._byEffectTag[f.effectTag])
        else
            for i = 1, #self._activeOrder do candidates[i] = self._activeOrder[i] end
        end

        local results = {}
        local tagBucket = f.effectTag and self._byEffectTag[f.effectTag] or nil
        local regBucket = f.regionID and self._byRegion[f.regionID] or nil
        local facBucket = f.factionID and self._byFaction[f.factionID] or nil
        local areaBucket = f.localAreaID and self._byLocalArea[f.localAreaID] or nil

        for i = 1, #candidates do
            local id = candidates[i]
            local ev = self._activeByID[id]
            if ev and isEventActiveAt(ev, nowHours) then
                local isGlobal = ev.scope == "global"
                local pass = true
                if f.scope and ev.scope ~= f.scope and not (isGlobal and f.includeGlobal) then pass = false end
                if pass and f.effectTag and (not tagBucket or not tagBucket[id]) then pass = false end
                if pass and f.regionID and not (isGlobal and f.includeGlobal) and (not regBucket or not regBucket[id]) then pass = false end
                if pass and f.factionID and not (isGlobal and f.includeGlobal) and (not facBucket or not facBucket[id]) then pass = false end
                if pass and f.localAreaID and not (isGlobal and f.includeGlobal) and (not areaBucket or not areaBucket[id]) then pass = false end
                if pass and f.eventType and ev.eventType ~= f.eventType then pass = false end
                if pass and f.source and ev.source ~= f.source then pass = false end
                if pass then results[#results + 1] = Util.clone(ev) end
            end
        end

        PC_Util.sort(results, compareWorldEventsByStart)
        return results
    end

    local MAX_EFFECT_CACHE = 128

    local function effectCacheKey(f, hasTime)
        return table.concat({
            tostring(f.scope or ""),
            tostring(f.regionID or ""),
            tostring(f.factionID or ""),
            tostring(f.settlementID or ""),
            tostring(f.localAreaID or ""),
            tostring(f.effectTag or ""),
            tostring(f.eventType or ""),
            tostring(f.source or ""),
            f.globalOnly and "1" or "0",
            f.includeGlobal and "1" or "0",
            hasTime and "t" or "n",
        }, "|")
    end

    function Registry:GetRevision()
        return tonumber(self._revision) or 0
    end

    function Registry:ClearEffectCache()
        self._effectCache = {}
        self._effectCacheCount = 0
    end

    function Registry:AggregateEffects(opts, nowHours)
        local t = nowHours ~= nil and I.finite(nowHours, nil) or nil
        local f = I.normalizeQueryFilter(opts)
        local rev = tonumber(self._revision) or 0
        local cacheKey = effectCacheKey(f, t ~= nil)
        local cache = self._effectCache
        local entry = cache and cache[cacheKey] or nil
        if entry and entry.revision == rev then
            if t == nil then
                return entry.result
            elseif t >= entry.validFrom and t < entry.validUntil then
                return entry.result
            end
        end

        local matched = self:QueryActive(opts, t)
        local combined = {}
        for key, spec in pairs(ScopedWorldEvents.EFFECT_SPECS) do combined[key] = spec.neutral end
        local eventIDs, maxSeverity = {}, 0
        local validFrom = -math.huge
        local validUntil = math.huge
        if t ~= nil then
            -- Bound cache window against ALL active events' startsAt/endsAt so
            -- future starts or pending expiries never serve stale O(1) entries.
            for idx = 1, #self._activeOrder do
                local ev = self._activeByID[self._activeOrder[idx]]
                if ev then
                    if ev.startsAt ~= nil then
                        if ev.startsAt <= t and ev.startsAt > validFrom then
                            validFrom = ev.startsAt
                        elseif ev.startsAt > t and ev.startsAt < validUntil then
                            validUntil = ev.startsAt
                        end
                    end
                    if ev.endsAt ~= nil then
                        if ev.endsAt <= t and ev.endsAt > validFrom then
                            validFrom = ev.endsAt
                        elseif ev.endsAt > t and ev.endsAt < validUntil then
                            validUntil = ev.endsAt
                        end
                    end
                end
            end
        end
        for i = 1, #matched do
            local ev = matched[i]
            eventIDs[#eventIDs + 1] = ev.eventID
            if ev.severity > maxSeverity then maxSeverity = ev.severity end
            for key, val in pairs(ev.effects) do
                local spec = I.effectSpecFor(key)
                if spec.mode == "multiplier" then
                    combined[key] = (combined[key] or spec.neutral) * val
                else
                    combined[key] = (combined[key] or spec.neutral) + val
                end
            end
        end
        for key, val in pairs(combined) do
            local spec = I.effectSpecFor(key)
            combined[key] = I.clamp(val, spec.min, spec.max, spec.neutral)
        end
        local result = {
            effects = combined,
            eventCount = #matched,
            eventIDs = eventIDs,
            maxSeverity = maxSeverity,
            revision = rev,
        }
        if not cache then
            cache = {}
            self._effectCache = cache
            self._effectCacheCount = 0
        elseif (self._effectCacheCount or 0) >= MAX_EFFECT_CACHE and not cache[cacheKey] then
            cache = {}
            self._effectCache = cache
            self._effectCacheCount = 0
        end
        if not cache[cacheKey] then
            self._effectCacheCount = (self._effectCacheCount or 0) + 1
        end
        cache[cacheKey] = {
            revision = rev,
            validFrom = validFrom,
            validUntil = validUntil,
            result = result,
        }
        return result
    end

    function Registry:GetHistory(limit)
        local maximum = math.max(0, math.floor(tonumber(limit) or #self._history))
        local out = {}
        for i = #self._history, math.max(1, #self._history - maximum + 1), -1 do
            out[#out + 1] = Util.clone(self._history[i])
        end
        return out
    end

    function Registry:GetStats()
        return {
            activeCount = #self._activeOrder,
            historyCount = #self._history,
            maxActive = self.maxActive,
            maxHistory = self.maxHistory,
            metrics = Util.clone(self._metrics),
        }
    end

    function Registry:OnEventRegistered(listener, opts) return addListener(self, "registered", listener, opts) end
    function Registry:OnEventExpired(listener, opts) return addListener(self, "expired", listener, opts) end
    function Registry:OnStateLoaded(listener, opts) return addListener(self, "state_loaded", listener, opts) end

    function Registry:Unsubscribe(tokenOrListener)
        local removed = 0
        for _, kind in ipairs({ "registered", "expired", "state_loaded" }) do
            local list = self._listeners[kind]
            for i = #list, 1, -1 do
                if list[i].token == tokenOrListener or list[i].fn == tokenOrListener then
                    table.remove(list, i)
                    removed = removed + 1
                end
            end
        end
        return removed
    end

    function Registry:ClearListeners(owner)
        local removed = 0
        for _, kind in ipairs({ "registered", "expired", "state_loaded" }) do
            local list = self._listeners[kind]
            for i = #list, 1, -1 do
                if owner == nil or list[i].owner == owner then
                    table.remove(list, i)
                    removed = removed + 1
                end
            end
        end
        return removed
    end

    function Registry:ToPayload()
        local events = {}
        for i = 1, #self._activeOrder do
            local ev = self._activeByID[self._activeOrder[i]]
            if ev then events[#events + 1] = Util.clone(ev) end
        end
        return {
            schema = ScopedWorldEvents.SCHEMA,
            schemaVersion = ScopedWorldEvents.SCHEMA_VERSION,
            events = events,
            history = Util.clone(self._history),
        }
    end

    function Registry:LoadPayload(payload, opts)
        opts = type(opts) == "table" and opts or {}
        if type(payload) ~= "table"
            or payload.schema ~= ScopedWorldEvents.SCHEMA
            or tonumber(payload.schemaVersion) ~= ScopedWorldEvents.SCHEMA_VERSION
        then
            return false, "scoped_world_events_schema_mismatch"
        end
        local nowHours = I.finite(opts.nowHours or opts.now, nil)
        self._activeByID, self._activeOrder = {}, {}
        self._byScopeGlobal, self._byRegion, self._byFaction = {}, {}, {}
        self._bySettlement, self._byLocalArea, self._byEffectTag = {}, {}, {}
        I.bumpRevision(self)
        self._historyRing:Clear()
        self._history = {}

        local hist = type(payload.history) == "table" and payload.history or {}
        local startIdx = math.max(1, #hist - self.maxHistory + 1)
        for i = startIdx, #hist do
            if type(hist[i]) == "table" then
                self._historyRing:Push(Util.clone(hist[i]))
            end
        end
        self._historyRing:ToArray(self._history)

        local events = type(payload.events) == "table" and payload.events or {}
        for i = 1, #events do
            local built = I.buildEvent(self, events[i], opts)
            if built then
                if nowHours ~= nil and built.endsAt ~= nil and nowHours >= built.endsAt then
                    I.pushHistory(self, built, "expired_on_load", nowHours)
                    self._metrics.expired = self._metrics.expired + 1
                else
                    self:Register(built, { notify = false, nowHours = nowHours })
                end
            end
        end

        if opts.notify ~= false then
            I.dispatchListeners(self._listeners.state_loaded, {
                source = "PsychopatzCore.Persistence",
                activeCount = #self._activeOrder,
                historyCount = #self._history,
                nowHours = nowHours,
                activeEvents = self:QueryActive(nil, nowHours),
            }, { action = "loaded", nowHours = nowHours })
        end
        return true
    end
end

return Role
