-- Utility (electricity, water) and season observation for PZWorldEventAdapter.
local Role = {}

function Role.attach(Adapter)
    local I = Adapter.Internal
    local Observer = I.Observer

    function Adapter.ReadUtilityAuthority(opts)
        opts = type(opts) == "table" and opts or {}
        local world = I.currentWorld(opts)
        local sb = I.currentSandbox(opts)
        local gt = I.currentGameTime(opts)

        local worldDays = I.finite(opts.worldDays, nil)
        if worldDays == nil and gt then
            if type(gt.getWorldAgeDaysSinceBegin) == "function" then
                worldDays = I.finite(gt:getWorldAgeDaysSinceBegin(), nil)
            elseif type(gt.getWorldAgeHours) == "function" then
                local hrs = I.finite(gt:getWorldAgeHours(), nil)
                if hrs ~= nil then worldDays = hrs / 24 end
            end
        end

        local powerKnown, powerOn, powerSource = false, nil, "unavailable"
        if type(opts.powerOn) == "boolean" then
            powerKnown, powerOn, powerSource = true, opts.powerOn, "injected_override"
        else
            local hasHydro = world ~= nil and type(world.isHydroPowerOn) == "function"
            local hasGrid = sb ~= nil and type(sb.doesPowerGridExist) == "function"
            if hasHydro or hasGrid then
                powerKnown = true
                local hydroState = true
                if hasHydro then hydroState = (world:isHydroPowerOn() == true) end
                local gridState = true
                if hasGrid then gridState = (sb:doesPowerGridExist() == true) end
                powerOn = hydroState and gridState
                powerSource = hasGrid and "SandboxOptions:doesPowerGridExist" or "IsoWorld:isHydroPowerOn"
            end
        end

        local waterKnown, waterOn, waterShutDay, waterSource = false, nil, nil, "unavailable"
        if type(opts.waterOn) == "boolean" then
            waterKnown, waterOn, waterSource = true, opts.waterOn, "injected_override"
        elseif sb ~= nil and type(sb.getWaterShutModifier) == "function" and worldDays ~= nil then
            waterShutDay = I.finite(sb:getWaterShutModifier(), nil)
            if waterShutDay ~= nil then
                waterKnown = true
                waterOn = (waterShutDay < 0) or (worldDays < waterShutDay)
                waterSource = "SandboxOptions:getWaterShutModifier"
            end
        end

        return {
            power = { known = powerKnown, on = powerOn, source = powerSource },
            water = { known = waterKnown, on = waterOn, shutDay = waterShutDay, worldDays = worldDays, source = waterSource },
            worldDays = worldDays,
        }
    end

    local function reconcileUtilityDomain(domainKey, authState, nowHours, cfg, opts)
        if not authState or authState.known ~= true then
            return nil, domainKey .. "_authority_unknown"
        end
        local prev = Observer.GetUtilityState(domainKey)
        local isOn = authState.on == true
        local wasCutoffEmitted = type(prev) == "table" and prev.cutoffEmitted == true

        if not isOn and not wasCutoffEmitted then
            local result, err = Observer.Observe({
                eventID = cfg.eventID,
                factID = cfg.factID,
                semanticType = cfg.cutoffSemanticType,
                factKind = "utility.state",
                sourceKind = "utility",
                vanillaSourceID = cfg.vanillaSourceID,
                phase = "transition",
                retention = "historical",
                provenance = "environmental",
                scope = "global",
                scopeID = "global",
                occurredAt = nowHours,
                observedAt = nowHours,
                severity = cfg.severity,
                salience = 0.9,
                subject = { id = "world:" .. domainKey, kind = "world_state" },
                effects = cfg.effects,
                metadata = { utility = domainKey, status = "off", authoritySource = authState.source },
                payload = {
                    utility = domainKey,
                    status = "off",
                    previousStatus = prev and (prev.on and "on" or "off") or "unknown",
                    authoritySource = authState.source,
                },
            }, opts)
            if result then
                Observer.SetUtilityState(domainKey, {
                    known = true, on = false, cutoffEmitted = true, changedAt = nowHours,
                })
            end
            return result, err
        elseif isOn and wasCutoffEmitted then
            local result, err = Observer.Observe({
                eventID = cfg.eventID,
                factID = cfg.factID,
                semanticType = cfg.restoreSemanticType,
                factKind = "utility.state",
                sourceKind = "utility",
                vanillaSourceID = cfg.vanillaSourceID,
                phase = "end",
                endReason = "utility_restored",
                retention = "historical",
                provenance = "environmental",
                scope = "global",
                scopeID = "global",
                occurredAt = nowHours,
                observedAt = nowHours,
                severity = 0.2,
                salience = 0.6,
                subject = { id = "world:" .. domainKey, kind = "world_state" },
                payload = {
                    utility = domainKey,
                    status = "on",
                    previousStatus = "off",
                    authoritySource = authState.source,
                },
            }, opts)
            if result then
                Observer.SetUtilityState(domainKey, {
                    known = true, on = true, cutoffEmitted = false, changedAt = nowHours,
                })
            end
            return result, err
        end

        if type(prev) ~= "table" or prev.on ~= isOn or prev.known ~= true then
            Observer.SetUtilityState(domainKey, {
                known = true, on = isOn, cutoffEmitted = wasCutoffEmitted, changedAt = nowHours,
            })
        end
        return nil, "unchanged"
    end

    function Adapter.ObserveUtilities(nowHours, opts)
        if not I.isAuthorityAllowed(opts) then
            return nil, "server_authority_required"
        end
        nowHours = I.finite(nowHours, nil) or Adapter.CurrentWorldHours(opts)
        local auth = Adapter.ReadUtilityAuthority(opts)
        local results = {}

        local powerRes, powerStatus = reconcileUtilityDomain("electricity", auth.power, nowHours, {
            eventID = "core:utility:electricity_cutoff",
            factID = "fact:core:utility.electricity_cutoff:global",
            cutoffSemanticType = "utility.electricity_cutoff",
            restoreSemanticType = "utility.electricity_restored",
            vanillaSourceID = "OnElectricityChanged",
            severity = 0.80,
            effects = { tradeScarcity = 0.25, moralePressure = 0.20 },
        }, opts)
        if powerRes then results[#results + 1] = powerRes end

        local waterRes, waterStatus = reconcileUtilityDomain("water", auth.water, nowHours, {
            eventID = "core:utility:water_cutoff",
            factID = "fact:core:utility.water_cutoff:global",
            cutoffSemanticType = "utility.water_cutoff",
            restoreSemanticType = "utility.water_restored",
            vanillaSourceID = "WaterShutModifier",
            severity = 0.80,
            effects = { foodAvailabilityPressure = 0.20, medicalDemand = 0.15, tradeScarcity = 0.25 },
        }, opts)
        if waterRes then results[#results + 1] = waterRes end

        return results, { electricity = powerStatus, water = waterStatus, authority = auth }
    end

    function Adapter.OnElectricityChanged()
        return Adapter.ObserveUtilities(Adapter.CurrentWorldHours())
    end

    function Adapter.ObserveSeason(nowHours, opts)
        if not I.isAuthorityAllowed(opts) then return nil, "server_authority_required" end
        opts = type(opts) == "table" and opts or {}
        nowHours = I.finite(nowHours, nil) or Adapter.CurrentWorldHours(opts)
        local cm = I.objectOrNil(opts.climateManager)
        if not cm and type(getClimateManager) == "function" then
            cm = I.objectOrNil(getClimateManager())
        end
        if not cm or type(cm.getSeasonName) ~= "function" then
            return nil, "season_authority_unavailable"
        end
        local seasonName = I.safeString(cm:getSeasonName(), 32)
        if not seasonName or seasonName == "unknown" then
            return nil, "season_unknown"
        end
        local prev = Observer.GetUtilityState("season")
        if type(prev) == "table" and prev.name == seasonName then
            return nil, "unchanged"
        end
        local hadPrev = type(prev) == "table" and type(prev.name) == "string"
        Observer.SetUtilityState("season", { name = seasonName, changedAt = nowHours })
        if not hadPrev then
            return nil, "initial_season_recorded"
        end
        local locRef = I.resolveWeatherLocation(opts)
        local regionID = locRef.regionID or "region:knox_weather"
        return Observer.Observe({
            eventID = "core:weather:season:" .. regionID,
            factID = "fact:core:weather.season_transition:" .. regionID .. ":" .. seasonName,
            semanticType = "weather.season_transition",
            factKind = "weather.season_transition",
            sourceKind = "weather",
            vanillaSourceID = "ClimateManager:getSeasonName",
            phase = "transition",
            retention = "historical",
            provenance = "environmental",
            preferredScope = "region",
            locationRef = locRef,
            occurredAt = nowHours,
            observedAt = nowHours,
            durationHours = 120,
            factTTLHours = 240,
            severity = 0.30,
            salience = 0.50,
            subject = { id = "season:" .. seasonName, kind = "region" },
            payload = { season = seasonName, previousSeason = prev.name },
        }, opts)
    end
end

return Role
