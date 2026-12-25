-- Weather stage discovery, live signal capture, and pipeline snapshot for DebugTriggers.
local Role = {}

function Role.attach(Triggers)
    local I = Triggers.Internal
    local PCUtil = I.PCUtil
    local EngineSignals = I.EngineSignals
    local Gossip = I.Gossip

    local SKIP_WEATHER_STAGES = {
        STAGE_START = true, STAGE_CLEARING = true, STAGE_INTERMEZZO = true, STAGE_MAX = true,
    }
    local EVENT_NAME_PATTERNS = {
        "alarm", "sound", "weather", "thunder", "chopper", "heli",
        "electric", "event", "storm", "blizzard", "gossip", "world",
    }

    local function formatStageLabel(constName)
        local clean = string.gsub(tostring(constName or ""), "^STAGE_", "")
        clean = string.gsub(string.lower(clean), "_", " ")
        return string.gsub(clean, "(%a)([%w']*)", function(first, rest)
            return string.upper(first) .. rest
        end)
    end

    local function isWorldEventHookName(name)
        local low = string.lower(tostring(name or ""))
        if string.sub(low, 1, 2) ~= "on" then return false end
        for i = 1, #EVENT_NAME_PATTERNS do
            if string.find(low, EVENT_NAME_PATTERNS[i], 1, true) ~= nil then return true end
        end
        return false
    end

    function Triggers.DiscoverWeatherStages()
        local found, seenID = {}, {}
        local wp = rawget(_G, "WeatherPeriod")
        if type(wp) == "table" or type(wp) == "userdata" then
            local okPairs = pcall(function()
                for k, v in pairs(wp) do
                    local name = tostring(k or "")
                    if string.sub(name, 1, 6) == "STAGE_" and not SKIP_WEATHER_STAGES[name] then
                        local num = tonumber(v)
                        if num ~= nil and not seenID[num] then
                            seenID[num] = true
                            found[#found + 1] = {
                                constName = name, stageID = math.floor(num),
                                label = formatStageLabel(name),
                                source = (num >= 10) and "Modded/Custom" or "Base PZ",
                            }
                        end
                    end
                end
            end)
            if not okPairs then found = {} end
        end
        if #found == 0 then
            found = {
                { constName = "STAGE_SHOWERS", stageID = 1, label = "Showers (Rain)", source = "Base PZ" },
                { constName = "STAGE_HEAVY_PRECIP", stageID = 2, label = "Heavy Precip", source = "Base PZ" },
                { constName = "STAGE_STORM", stageID = 3, label = "Thunderstorm", source = "Base PZ" },
                { constName = "STAGE_MODERATE", stageID = 5, label = "Moderate Rain", source = "Base PZ" },
                { constName = "STAGE_DRIZZLE", stageID = 6, label = "Drizzle", source = "Base PZ" },
                { constName = "STAGE_BLIZZARD", stageID = 7, label = "Blizzard (Cold)", source = "Base PZ" },
                { constName = "STAGE_TROPICAL_STORM", stageID = 8, label = "Tropical Storm", source = "Base PZ" },
            }
        end
        PCUtil.sort(found, I.sortStageAsc)
        return found
    end

    function Triggers.SetLiveCapture(enabled)
        local want = enabled == true
        if want == Triggers.liveCaptureEnabled then return Triggers.liveCaptureEnabled end
        Triggers.liveCaptureEnabled = want
        if want then
            EngineSignals.Subscribe("*", Triggers.MONITOR_SUB_ID, function(sig)
                if type(sig) ~= "table" then return end
                Triggers._feedSeq = (tonumber(Triggers._feedSeq) or 0) + 1
                local subs = EngineSignals._subscribers and EngineSignals._subscribers[sig.type] or nil
                local subCount = 0
                if type(subs) == "table" then
                    for k in pairs(subs) do
                        if k ~= Triggers.MONITOR_SUB_ID then subCount = subCount + 1 end
                    end
                end
                local detailParts = {}
                if sig.origin then detailParts[#detailParts + 1] = "origin=" .. tostring(sig.origin) end
                if sig.category then detailParts[#detailParts + 1] = "cat=" .. tostring(sig.category) end
                if sig.soundName and sig.soundName ~= "" then detailParts[#detailParts + 1] = "sound=" .. tostring(sig.soundName) end
                if sig.weather then detailParts[#detailParts + 1] = "weather=" .. tostring(sig.weather) end
                if sig.phase then detailParts[#detailParts + 1] = "phase=" .. tostring(sig.phase) end
                if sig.hydroPowerOn ~= nil then detailParts[#detailParts + 1] = "powerOn=" .. tostring(sig.hydroPowerOn) end
                if sig.x ~= nil and sig.y ~= nil then
                    detailParts[#detailParts + 1] = "(" .. tostring(math.floor(tonumber(sig.x) or 0))
                        .. "," .. tostring(math.floor(tonumber(sig.y) or 0)) .. ")"
                end
                detailParts[#detailParts + 1] = "subs=" .. tostring(subCount)
                Triggers.liveFeed[#Triggers.liveFeed + 1] = {
                    seq = Triggers._feedSeq,
                    signalType = tostring(sig.type or "?"),
                    worldAgeHours = tonumber(sig.worldAgeHours) or EngineSignals.GetWorldAgeHours(),
                    detail = table.concat(detailParts, " | "),
                }
                while #Triggers.liveFeed > Triggers.MAX_LIVE_FEED do
                    table.remove(Triggers.liveFeed, 1)
                end
            end, 999)
        else
            EngineSignals.Unsubscribe("*", Triggers.MONITOR_SUB_ID)
        end
        return Triggers.liveCaptureEnabled
    end

    function Triggers.ClearLiveFeed()
        Triggers.liveFeed = {}
        return true
    end

    function Triggers.BuildDiscoverySnapshot()
        Triggers.SyncDynamicWeatherTriggers()

        local signalTypesSet = {}
        for _, sigType in pairs(EngineSignals.TYPES or {}) do
            signalTypesSet[tostring(sigType)] = true
        end
        for sigType in pairs(EngineSignals._subscribers or {}) do
            if sigType ~= "*" then signalTypesSet[tostring(sigType)] = true end
        end
        local signalKeys = {}
        for k in pairs(signalTypesSet) do signalKeys[#signalKeys + 1] = k end
        PCUtil.sort(signalKeys, I.sortTextAsc)

        local signals = {}
        for i = 1, #signalKeys do
            local sigType = signalKeys[i]
            local bucket = EngineSignals._subscribers and EngineSignals._subscribers[sigType] or {}
            local subIDs = {}
            for id in pairs(bucket) do
                if id ~= Triggers.MONITOR_SUB_ID then subIDs[#subIDs + 1] = tostring(id) end
            end
            PCUtil.sort(subIDs, I.sortTextAsc)
            signals[#signals + 1] = {
                signalType = sigType, subscriberCount = #subIDs, subscribers = subIDs,
                isCustomModded = (EngineSignals.TYPES and EngineSignals.TYPES[sigType] == nil) == true,
            }
        end

        local engineHooks = {}
        if type(Events) == "table" then
            local hookNames = {}
            for evName in pairs(Events) do
                if isWorldEventHookName(evName) then hookNames[#hookNames + 1] = tostring(evName) end
            end
            PCUtil.sort(hookNames, I.sortTextAsc)
            for i = 1, #hookNames do
                local name = hookNames[i]
                engineHooks[#engineHooks + 1] = {
                    name = name,
                    observedByCore = (EngineSignals._hookedEvents and EngineSignals._hookedEvents[name] == true) == true,
                }
            end
        end

        local scopedActive = {}
        local swe = PsychopatzCore and PsychopatzCore.ScopedWorldEvents or nil
        if swe and type(swe.ListActive) == "function" then
            local okList, active = pcall(swe.ListActive, EngineSignals.GetWorldAgeHours())
            if okList and type(active) == "table" then
                for i = 1, #active do
                    local ev = active[i]
                    if type(ev) == "table" then
                        scopedActive[#scopedActive + 1] = {
                            id = tostring(ev.eventID or ev.id or i),
                            kind = tostring(ev.kind or ev.eventType or "?"),
                            source = tostring(ev.source or ev.ownerMod or "unknown"),
                            scope = tostring(ev.scope or "global"),
                        }
                    end
                end
            end
        end

        local gossipTopics = {}
        if Gossip and type(Gossip.ListTopics) == "function" then
            local topics = Gossip.ListTopics() or {}
            for i = 1, #topics do
                local t = topics[i]
                gossipTopics[#gossipTopics + 1] = {
                    id = tostring(t.id or "?"),
                    label = tostring(t.label or t.id or "?"),
                    domain = tostring(t.domain or "world"),
                }
            end
        end

        local triggerRows = {}
        local allTrigs = Triggers.List()
        for i = 1, #allTrigs do
            local tr = allTrigs[i]
            triggerRows[#triggerRows + 1] = {
                id = tr.id, label = tr.label, category = tr.category,
                sourceMod = tr.sourceMod, description = tr.description,
                order = tr.order, variant = tr.variant,
                usesCoords = tr.usesCoords, native = tr.native,
            }
        end

        local feed = {}
        for i = #Triggers.liveFeed, 1, -1 do feed[#feed + 1] = Triggers.liveFeed[i] end

        return {
            worldAgeHours = EngineSignals.GetWorldAgeHours(),
            liveCaptureEnabled = Triggers.liveCaptureEnabled == true,
            triggers = triggerRows,
            weatherStages = Triggers.DiscoverWeatherStages(),
            signals = signals,
            engineHooks = engineHooks,
            scopedWorldEvents = scopedActive,
            gossipTopics = gossipTopics,
            liveFeed = feed,
        }
    end
end

return Role
