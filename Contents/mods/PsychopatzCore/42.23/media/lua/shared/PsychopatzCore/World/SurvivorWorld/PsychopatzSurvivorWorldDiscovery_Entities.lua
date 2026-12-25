-- World entity providers, resolution, and discovery snapshot builder.
local Role = {}

function Role.attach(Discovery)
    local I = Discovery.Internal
    local PCUtil = I.PCUtil

    local function compareProviderDesc(left, right)
        if left.priority == right.priority then return left.id < right.id end
        return left.priority > right.priority
    end

    local function compareEntityByKindAndId(left, right)
        if left.kind ~= right.kind then return left.kind < right.kind end
        return left.entityID < right.entityID
    end

    function I.entityPoint(value)
        if type(value) ~= "table" then return nil end
        local x, y = tonumber(value.x), tonumber(value.y)
        if not x or not y then return nil end
        return { x = x, y = y, z = tonumber(value.z) or 0 }
    end

    local function factionInfo(registry, factionID)
        local faction = factionID and registry:GetFaction(factionID) or nil
        if not faction then return nil, nil, nil, nil, nil end
        local presentation = type(faction.presentation) == "table" and faction.presentation or nil
        local banner = (type(faction.banner) == "table" and faction.banner)
            or (presentation and type(presentation.banner) == "table" and presentation.banner) or nil
        local color = (type(faction.color) == "table" and faction.color)
            or (presentation and type(presentation.color) == "table" and presentation.color) or nil
        return faction.name, faction.archetypeID, banner, presentation, color
    end

    local function communityEntity(registry, community)
        if not community or community.status ~= "active" then return nil end
        local home = community.home or {}
        if tonumber(home.x) == nil or tonumber(home.y) == nil then return nil end
        local factionName, archetypeID, factionBanner, factionPresentation, factionColor =
            factionInfo(registry, community.factionID)
        return {
            entityID = community.id, kind = "community", name = community.name,
            factionID = community.factionID, factionName = factionName,
            factionBanner = factionBanner, factionPresentation = factionPresentation,
            factionColor = factionColor, archetypeID = archetypeID,
            x = tonumber(home.x), y = tonumber(home.y), z = tonumber(home.z) or 0,
            population = tonumber(community.population) or #(community.memberActorIDs or {}),
            status = community.status,
        }
    end

    local function groupEntity(registry, group, now)
        if not group then return nil end
        local position = I.entityPoint(registry:ProjectGroupPosition(group.id, now))
            or I.entityPoint(group.location)
        if not position then return nil end
        local factionName, archetypeID, factionBanner, factionPresentation, factionColor =
            factionInfo(registry, group.factionID)
        return {
            entityID = group.id, kind = "group",
            name = factionName or group.groupType or "Mobile group",
            factionID = group.factionID, factionName = factionName,
            factionBanner = factionBanner, factionPresentation = factionPresentation,
            factionColor = factionColor, archetypeID = archetypeID,
            groupType = group.groupType,
            x = position.x, y = position.y, z = position.z,
            population = #(group.memberActorIDs or {}),
            state = group.state, mission = group.mission,
        }
    end

    function Discovery.RegisterEntityProvider(id, definition)
        id = tostring(id or "")
        if id == "" or type(definition) ~= "table" or type(definition.list) ~= "function" then
            return false, "invalid_discovery_provider"
        end
        Discovery.EntityProviders[id] = { priority = tonumber(definition.priority) or 100, list = definition.list }
        return true
    end

    function Discovery.UnregisterEntityProvider(id)
        id = tostring(id or "")
        if id == "" or not Discovery.EntityProviders[id] then return false end
        Discovery.EntityProviders[id] = nil
        return true
    end

    local function providerList()
        local output = {}
        for id, definition in pairs(Discovery.EntityProviders) do
            output[#output + 1] = { id = id, priority = tonumber(definition.priority) or 100, list = definition.list }
        end
        PCUtil.sort(output, compareProviderDesc)
        return output
    end

    local function normalizeExternalEntity(value, providerID)
        value = type(value) == "table" and value or {}
        local kind = Discovery.Kind(value.kind)
        local id = I.safeID(value.entityID or value.id or value.signalID)
        local position = I.entityPoint(value.position or value)
        if not kind or not id or not position then return nil end
        return {
            entityID = id, kind = kind, name = tostring(value.name or id),
            factionID = I.safeID(value.factionID or value.factionId),
            factionName = value.factionName and tostring(value.factionName) or nil,
            factionBanner = type(value.factionBanner) == "table" and value.factionBanner or nil,
            factionPresentation = type(value.factionPresentation) == "table" and value.factionPresentation or nil,
            factionColor = type(value.factionColor) == "table" and value.factionColor or nil,
            archetypeID = value.archetypeID and tostring(value.archetypeID) or nil,
            x = position.x, y = position.y, z = position.z,
            population = tonumber(value.population), provider = providerID,
        }
    end

    function Discovery.ListWorldEntities(registry, now)
        if type(registry) ~= "table" then return {} end
        local output, seen = {}, {}
        for _, community in ipairs(registry:ListCommunities()) do
            local entity = communityEntity(registry, community)
            if entity then seen[entity.kind .. ":" .. entity.entityID] = true; output[#output + 1] = entity end
        end
        for _, group in ipairs(registry:ListGroups()) do
            local entity = groupEntity(registry, group, now)
            if entity then seen[entity.kind .. ":" .. entity.entityID] = true; output[#output + 1] = entity end
        end
        for _, provider in ipairs(providerList()) do
            local ok, entities = pcall(provider.list, registry, now)
            if ok and type(entities) == "table" then
                for _, value in ipairs(entities) do
                    local entity = normalizeExternalEntity(value, provider.id)
                    if entity then
                        local key = entity.kind .. ":" .. entity.entityID
                        if not seen[key] then seen[key] = true; output[#output + 1] = entity end
                    end
                end
            end
        end
        PCUtil.sort(output, compareEntityByKindAndId)
        return output
    end

    function Discovery.ResolveEntity(registry, kind, id, now)
        kind, id = Discovery.Kind(kind), I.safeID(id)
        if not kind or not id then return nil end
        for _, entity in ipairs(Discovery.ListWorldEntities(registry, now)) do
            if entity.kind == kind and entity.entityID == id then return entity end
        end
        return nil
    end

    local function approximate(value, id, axis)
        local hash = axis == "x" and 17 or 31
        local token = tostring(id or "") .. axis
        for index = 1, #token do hash = (hash * 33 + string.byte(token, index)) % 9973 end
        return tonumber(value) + ((hash % 161) - 80)
    end

    function Discovery.BuildSnapshot(registry, key, now)
        key = I.safeID(key)
        if not key then return { state = "error", reason = "player_key_required", entities = {} } end
        local discovery = registry:GetDiscovery()
        local player = discovery.players[key] or I.emptyPlayer()
        local current = {}
        for _, entity in ipairs(Discovery.ListWorldEntities(registry, now)) do
            current[entity.kind .. ":" .. entity.entityID] = entity
        end

        local entities = {}
        for _, kind in ipairs({ "community", "group", "signal" }) do
            for entityID, entry in pairs(player.entities[kind] or {}) do
                local live = current[kind .. ":" .. entityID]
                local phase = Discovery.ClampPhase(entry.phase)
                local x, y = live and live.x or entry.x, live and live.y or entry.y
                if phase == Discovery.PHASE_RUMORED and x ~= nil and y ~= nil then
                    x, y = approximate(x, entityID, "x"), approximate(y, entityID, "y")
                end
                local factionKnown = entry.factionKnown == true or phase >= Discovery.PHASE_CONTACTED
                local factionID = factionKnown and (entry.factionID or live and live.factionID) or nil
                local factionName = factionKnown and (entry.factionName or live and live.factionName) or nil
                entities[#entities + 1] = {
                    entityID = entityID, kind = kind, phase = phase,
                    phaseName = Discovery.PhaseName(phase),
                    source = entry.source, discoveredAt = entry.discoveredAt, updatedAt = entry.updatedAt,
                    arrivalState = Discovery.ArrivalState(entry.arrivalState),
                    searchedAt = tonumber(entry.searchedAt) or 0,
                    contactedAt = tonumber(entry.contactedAt) or 0,
                    presenceStatus = Discovery.PresenceStatus(entry.presenceStatus),
                    name = phase >= Discovery.PHASE_CONTACTED and live and live.name or nil,
                    factionID = factionID, factionKnown = factionKnown, factionName = factionName,
                    factionBanner = factionKnown and (type(entry.factionBanner) == "table" and entry.factionBanner
                        or (live and type(live.factionBanner) == "table" and live.factionBanner) or nil) or nil,
                    factionPresentation = factionKnown and (type(entry.factionPresentation) == "table" and entry.factionPresentation
                        or (live and type(live.factionPresentation) == "table" and live.factionPresentation) or nil) or nil,
                    factionColor = factionKnown and (type(entry.factionColor) == "table" and entry.factionColor
                        or (live and type(live.factionColor) == "table" and live.factionColor) or nil) or nil,
                    groupType = phase >= Discovery.PHASE_LOCATED and live and live.groupType or nil,
                    population = phase >= Discovery.PHASE_CONTACTED and live and live.population or nil,
                    x = x, y = y, z = live and live.z or entry.z or 0,
                    approximate = phase == Discovery.PHASE_RUMORED,
                }
            end
        end
        PCUtil.sort(entities, compareEntityByKindAndId)
        return {
            state = "known", playerKey = key, revision = tonumber(player.revision) or 0,
            entities = entities, lastRadioScanAt = tonumber(player.lastRadioScanAt) or 0,
            radioScanCount = tonumber(player.radioScanCount) or 0, serverWorldHour = tonumber(now) or 0,
        }
    end
end

return Role
