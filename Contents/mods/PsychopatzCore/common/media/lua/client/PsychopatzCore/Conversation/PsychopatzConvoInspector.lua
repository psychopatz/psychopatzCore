-- Shared, zero-cost-when-OFF Convo & Beats Inspector backend for PsychopatzCore.
-- Mod-agnostic provider architecture: ProjectHoomans, DynamicTrading (standalone
-- or expanded), and any future PsychopatzCore adopter register their dialogue
-- catalogs, nearby/abstract actors, director brain snapshots, and test hooks.
-- Kahlua2 / Lua 5.1 safe.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoInspector = PsychopatzCore.ConvoInspector or {}

local Inspector = PsychopatzCore.ConvoInspector

Inspector.VERSION = 1
Inspector.MAX_FEED = 64

local providers = {}
local providerOrder = {}
local captureEnabled = false
local clientFeed = nil
local feedSeq = 0
local lastProbeResult = nil

local function nowMs()
    if getTimestampMs then
        local ok, v = pcall(getTimestampMs)
        if ok and tonumber(v) then return tonumber(v) end
    end
    if getTimeInMillis then
        local ok, v = pcall(getTimeInMillis)
        if ok and tonumber(v) then return tonumber(v) end
    end
    return 0
end

local function safeSort(list, cmp)
    if type(list) ~= "table" or #list < 2 then return list end
    local util = PsychopatzCore and PsychopatzCore.Util or nil
    if util and type(util.sort) == "function" then
        return util.sort(list, cmp)
    end
    for i = 2, #list do
        local key = list[i]
        local j = i - 1
        while j >= 1 and cmp(key, list[j]) do
            list[j + 1] = list[j]
            j = j - 1
        end
        list[j + 1] = key
    end
    return list
end

local function compareProviderEntry(a, b)
    local oa = tonumber(a.order) or 50
    local ob = tonumber(b.order) or 50
    if oa ~= ob then return oa < ob end
    return tostring(a.id) < tostring(b.id)
end

local function compareDialogueEntry(a, b)
    if a.id ~= b.id then return a.id < b.id end
    return tostring(a.provider or "") < tostring(b.provider or "")
end

local function compareFeedEntry(a, b)
    local ta = tonumber(a.ts) or 0
    local tb = tonumber(b.ts) or 0
    if ta ~= tb then return ta > tb end
    return (tonumber(a.seq) or 0) > (tonumber(b.seq) or 0)
end

local function onClientFlavorTelemetry(kind, data)
    if not captureEnabled or type(data) ~= "table" then return end
    if clientFeed == nil then clientFeed = {} end
    feedSeq = feedSeq + 1
    local isDelivered = (kind == "delivered")
    local speaker = tostring(data.speakerID or "NPC")
    local preview = isDelivered
        and tostring(data.text or "")
        or ("Dropped by client: " .. tostring(data.reason or "rejected"))
    table.insert(clientFeed, 1, {
        seq = feedSeq,
        ts = nowMs(),
        provider = "PsychopatzCore",
        status = isDelivered and "SPOKE" or "CLIENT_DROP",
        speaker = speaker,
        listener = "",
        poolID = tostring(data.family or data.eventType or "social_flavor"),
        summary = (isDelivered and "[SPOKE] " or "[CLIENT DROP] ") .. speaker .. ": " .. preview,
        detail = isDelivered
            and ("lane=" .. tostring(data.lane or "beat") .. " | event=" .. tostring(data.eventType or data.family or "flavor"))
            or ("reason=" .. tostring(data.reason or "rejected") .. " | lane=" .. tostring(data.lane or "beat")),
        text = isDelivered and tostring(data.text or "") or nil,
        reason = not isDelivered and tostring(data.reason or "rejected") or nil,
        lane = tostring(data.lane or ""),
        eventID = tostring(data.eventID or ""),
    })
    while #clientFeed > Inspector.MAX_FEED do
        table.remove(clientFeed)
    end
end

function Inspector.RegisterProvider(id, spec)
    id = tostring(id or "")
    if id == "" or type(spec) ~= "table" then return false end
    local isNew = (providers[id] == nil)
    spec.id = id
    spec.label = tostring(spec.label or id)
    spec.order = tonumber(spec.order) or 50
    providers[id] = spec
    if isNew then
        providerOrder[#providerOrder + 1] = spec
    else
        for i = 1, #providerOrder do
            if providerOrder[i].id == id then
                providerOrder[i] = spec
                break
            end
        end
    end
    safeSort(providerOrder, compareProviderEntry)
    if captureEnabled and type(spec.setCaptureEnabled) == "function" then
        pcall(spec.setCaptureEnabled, true)
    end
    return true
end

function Inspector.UnregisterProvider(id)
    id = tostring(id or "")
    if not providers[id] then return false end
    providers[id] = nil
    for i = #providerOrder, 1, -1 do
        if providerOrder[i].id == id then
            table.remove(providerOrder, i)
            break
        end
    end
    return true
end

function Inspector.ListProviders()
    local out = {}
    for i = 1, #providerOrder do
        local p = providerOrder[i]
        out[#out + 1] = { id = p.id, label = p.label, order = p.order }
    end
    return out
end

function Inspector.IsCaptureEnabled()
    return captureEnabled == true
end

function Inspector.SetCaptureEnabled(enabled)
    enabled = enabled == true
    captureEnabled = enabled
    local flavor = PsychopatzCore and PsychopatzCore.SocialFlavorClient or nil
    if flavor and type(flavor.SetTelemetryObserver) == "function" then
        flavor.SetTelemetryObserver(enabled and onClientFlavorTelemetry or nil)
    end
    for i = 1, #providerOrder do
        local p = providerOrder[i]
        if type(p.setCaptureEnabled) == "function" then
            pcall(p.setCaptureEnabled, enabled)
        end
    end
    return captureEnabled
end

function Inspector.ClearCapture()
    clientFeed = nil
    feedSeq = 0
    lastProbeResult = nil
    for i = 1, #providerOrder do
        local p = providerOrder[i]
        if type(p.clearCapture) == "function" then
            pcall(p.clearCapture)
        end
    end
    return true
end

function Inspector.RequestRefresh(providerFilter)
    for i = 1, #providerOrder do
        local p = providerOrder[i]
        if (not providerFilter or providerFilter == "ALL" or p.id == providerFilter)
            and type(p.requestRefresh) == "function"
        then
            pcall(p.requestRefresh)
        end
    end
    return true
end

function Inspector.ProbeLocalChat(providerFilter)
    for i = 1, #providerOrder do
        local p = providerOrder[i]
        if (not providerFilter or providerFilter == "ALL" or p.id == providerFilter)
            and type(p.probeLocalChat) == "function"
        then
            local ok, res = pcall(p.probeLocalChat)
            if ok and type(res) == "table" then
                lastProbeResult = res
                return res
            end
        end
    end
    lastProbeResult = { ok = false, summary = "No active provider supports local chat probing." }
    return lastProbeResult
end

function Inspector.GetLastProbeResult()
    return lastProbeResult
end

function Inspector.ListDialogues(providerFilter, searchText)
    local needle = string.lower(tostring(searchText or ""))
    local out = {}
    local seen = {}
    for i = 1, #providerOrder do
        local p = providerOrder[i]
        if not providerFilter or providerFilter == "ALL" or p.id == providerFilter then
            if type(p.listDialogues) == "function" then
                local ok, items = pcall(p.listDialogues, needle)
                if ok and type(items) == "table" then
                    for j = 1, #items do
                        local item = items[j]
                        if type(item) == "table" and item.id then
                            local key = tostring(p.id) .. ":" .. tostring(item.id)
                            if not seen[key] then
                                seen[key] = true
                                item.provider = item.provider or p.id
                                item.providerLabel = item.providerLabel or p.label
                                out[#out + 1] = item
                            end
                        end
                    end
                end
            end
        end
    end
    safeSort(out, compareDialogueEntry)
    return out
end

function Inspector.ListTestActors(providerFilter)
    local out = {}
    local seen = {}
    for i = 1, #providerOrder do
        local p = providerOrder[i]
        if not providerFilter or providerFilter == "ALL" or p.id == providerFilter then
            if type(p.listTestActors) == "function" then
                local ok, items = pcall(p.listTestActors)
                if ok and type(items) == "table" then
                    for j = 1, #items do
                        local a = items[j]
                        if type(a) == "table" and a.id ~= nil then
                            local k = tostring(a.id)
                            if not seen[k] then
                                seen[k] = true
                                a.provider = a.provider or p.id
                                out[#out + 1] = a
                            end
                        end
                    end
                end
            end
        end
    end
    return out
end

function Inspector.TestDialogue(dialogueItem, speakerActor, listenerActor, overrides)
    if type(dialogueItem) ~= "table" or not dialogueItem.id then
        return { ok = false, reason = "Select a dialogue first." }
    end
    local p = providers[tostring(dialogueItem.provider or "")]
    if not p or type(p.testDialogue) ~= "function" then
        return { ok = false, reason = "Provider does not support live testing for this dialogue." }
    end
    local ok, res = pcall(p.testDialogue, dialogueItem.id, speakerActor, listenerActor, overrides or {})
    if ok and type(res) == "table" then
        return res
    end
    return { ok = false, reason = tostring(res or "test_failed") }
end

function Inspector.GetLiveFeed(providerFilter, limit)
    local cap = tonumber(limit) or Inspector.MAX_FEED
    local merged = {}
    if type(clientFeed) == "table" then
        for i = 1, #clientFeed do
            merged[#merged + 1] = clientFeed[i]
        end
    end
    for i = 1, #providerOrder do
        local p = providerOrder[i]
        if not providerFilter or providerFilter == "ALL" or p.id == providerFilter then
            if type(p.getLiveFeed) == "function" then
                local ok, rows = pcall(p.getLiveFeed, cap)
                if ok and type(rows) == "table" then
                    for j = 1, #rows do
                        local r = rows[j]
                        if type(r) == "table" then
                            r.provider = r.provider or p.label
                            merged[#merged + 1] = r
                        end
                    end
                end
            end
        end
    end
    safeSort(merged, compareFeedEntry)
    local out = {}
    for i = 1, math.min(#merged, cap) do
        out[i] = merged[i]
    end
    return out
end

function Inspector.GetActiveConversationHosts()
    local conv = PsychopatzCore and PsychopatzCore.Conversation or nil
    if not conv or type(conv.GetActiveHosts) ~= "function" then
        return {}
    end
    local hosts = conv.GetActiveHosts()
    local out = {}
    for i = 1, #(hosts or {}) do
        local h = hosts[i]
        if h and h.closed ~= true and type(h.getDiagnostics) == "function" then
            local ok, diag = pcall(h.getDiagnostics, h)
            if ok and type(diag) == "table" then
                out[#out + 1] = diag
            end
        end
    end
    return out
end

function Inspector.GetBrainSnapshot(providerFilter)
    local settingsRows = {
        { label = "Live Capture", value = captureEnabled and "ON (recording)" or "OFF (zero overhead)" },
    }
    local activeHosts = Inspector.GetActiveConversationHosts()
    if #activeHosts > 0 then
        for i = 1, #activeHosts do
            local d = activeHosts[i]
            settingsRows[#settingsRows + 1] = {
                label = "Active Host (" .. tostring(d.surface or "?") .. ")",
                value = "medium=" .. tostring(d.medium or "?")
                    .. " npc=" .. tostring(d.npcID or "?")
                    .. " rev=" .. tostring(d.knowledgeRevision or 0)
                    .. " busy=" .. tostring(d.busy == true)
                    .. " choices=" .. tostring(#(d.activeChoiceIDs or {}))
                    .. (d.lastSocialAct and (" act=" .. tostring(d.lastSocialAct)) or "")
                    .. ((tonumber(d.hostilityCount) or 0) > 0 and (" host=" .. tostring(d.hostilityCount)) or ""),
            }
        end
    end
    local flavor = PsychopatzCore and PsychopatzCore.SocialFlavorClient or nil
    if flavor and type(flavor.GetCadenceConfig) == "function" then
        local cfg = flavor.GetCadenceConfig()
        settingsRows[#settingsRows + 1] = {
            label = "Client Speech Cadence",
            value = tostring(cfg.effectiveAmbientCadenceMs or 4500) .. "ms (ambient=" .. tostring(cfg.ambientEnabled ~= false) .. ")",
        }
    end
    local nearbyActors = {}
    local topDrops = {}
    for i = 1, #providerOrder do
        local p = providerOrder[i]
        if not providerFilter or providerFilter == "ALL" or p.id == providerFilter then
            if type(p.getBrainSnapshot) == "function" then
                local ok, snap = pcall(p.getBrainSnapshot)
                if ok and type(snap) == "table" then
                    if type(snap.settingsRows) == "table" then
                        for j = 1, #snap.settingsRows do
                            settingsRows[#settingsRows + 1] = snap.settingsRows[j]
                        end
                    end
                    if type(snap.nearbyActors) == "table" then
                        for j = 1, #snap.nearbyActors do
                            nearbyActors[#nearbyActors + 1] = snap.nearbyActors[j]
                        end
                    end
                    if type(snap.topDrops) == "table" then
                        for j = 1, #snap.topDrops do
                            topDrops[#topDrops + 1] = snap.topDrops[j]
                        end
                    end
                end
            end
        end
    end
    if lastProbeResult then
        settingsRows[#settingsRows + 1] = {
            label = "Last Local Chat Probe",
            value = tostring(lastProbeResult.summary or (lastProbeResult.ok and "Triggered" or "None")),
        }
    end
    return {
        captureEnabled = captureEnabled == true,
        settingsRows = settingsRows,
        nearbyActors = nearbyActors,
        topDrops = topDrops,
    }
end

function Inspector.GetAllocatedState()
    return {
        captureEnabled = captureEnabled == true,
        hasClientFeed = clientFeed ~= nil,
        providerCount = #providerOrder,
    }
end

function Inspector.ResetForTests()
    Inspector.SetCaptureEnabled(false)
    Inspector.ClearCapture()
    providers = {}
    providerOrder = {}
    return true
end

return Inspector
