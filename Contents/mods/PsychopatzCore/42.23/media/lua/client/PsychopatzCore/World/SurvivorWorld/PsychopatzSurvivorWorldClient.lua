-- Client facade for SurvivorWorld actor projections, discovery, and selection state.
require "PsychopatzCore/00_PsychopatzCore_Init"

local ProjectionClient = require "PsychopatzCore/Actors/PsychopatzActorProjectionClient"
local ActorNames = require "PsychopatzCore/Actors/PsychopatzActorNames"
local Presentation = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldPresentation"
local Presence = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldPresence"

PsychopatzCore.SurvivorWorldClient = PsychopatzCore.SurvivorWorldClient or {}
local Client = PsychopatzCore.SurvivorWorldClient

Client.SOURCE_ID = "SurvivorWorld"
Client.COMMAND_DISCOVERY_SNAPSHOT = "SurvivorWorldDiscoverySnapshot"
Client.COMMAND_DISCOVERY_REQUEST = "SurvivorWorldDiscoveryRequest"
Client.COMMAND_DISCOVERY_ACTION = "SurvivorWorldDiscoveryAction"
Client.COMMAND_PRESENCE_DEBUG = Presence.COMMAND
Client.DiscoverySnapshot = Client.DiscoverySnapshot or { state = "unknown", entities = {}, revision = 0 }
Client.Selection = Client.Selection or Presentation.NewSelection()
Client.DEFAULT_ACTOR_REFRESH_MS = 1000
Client.ACTOR_PRESENTATION_REFRESH_MS = 500
Client.DEFAULT_DISCOVERY_REFRESH_MS = 10000
Client.LastActorRequestAt = Client.LastActorRequestAt or nil
Client.LastDiscoveryRequestAt = Client.LastDiscoveryRequestAt or nil
Client.ActorKnowledgeProviders = Client.ActorKnowledgeProviders or {}
Client.ActorKnowledgeRequestAt = Client.ActorKnowledgeRequestAt or {}
Client.ACTOR_KNOWLEDGE_REQUEST_MS = 2000
Client.ActorPresentationCache = Client.ActorPresentationCache or nil

Client.Internal = Client.Internal or {}
local I = Client.Internal
I.ActorNames = ActorNames

function I.nowMs()
    if type(getTimestampMs) == "function" then
        local value = getTimestampMs()
        if tonumber(value) then return tonumber(value) end
    end
    if type(getTimeInMillis) == "function" then
        local value = getTimeInMillis()
        if tonumber(value) then return tonumber(value) end
    end
    return nil
end

local function commandModule()
    return PsychopatzCore.COMMAND_MODULE or "PsychopatzCore"
end

local function localPlayer()
    return getSpecificPlayer and getSpecificPlayer(0) or (getPlayer and getPlayer() or nil)
end

function Client.RequestActors(options)
    local ok, reason = ProjectionClient.Request(Client.SOURCE_ID, options)
    if ok then Client.LastActorRequestAt = I.nowMs() end
    return ok, reason
end

function Client.RequestActorsIfDue(intervalMs, force)
    intervalMs = math.max(0, tonumber(intervalMs) or Client.DEFAULT_ACTOR_REFRESH_MS)
    local now = I.nowMs()
    if force ~= true and now ~= nil and Client.LastActorRequestAt ~= nil
        and now - Client.LastActorRequestAt < intervalMs
    then return false, "not_due" end
    return Client.RequestActors({ includeKnownRevision = force ~= true })
end

function Client.CanUseDebugPresentation()
    local debugAPI = PsychopatzCore.Debug
    return debugAPI and type(debugAPI.CanUse) == "function" and debugAPI.CanUse(localPlayer()) == true or false
end

function Client.SetDebugPresentationEnabled(enabled)
    if enabled == true and not Client.CanUseDebugPresentation() then return false, "not_authorized" end
    Client.DebugPresentationEnabled = enabled == true
    return true
end

function Client.CanUsePresenceDebug()
    local debugAPI = PsychopatzCore.Debug
    return Presence.IsOverrideEnabled() and debugAPI and type(debugAPI.CanUse) == "function"
        and debugAPI.CanUse(localPlayer()) == true or false
end

function Client.RequestPresenceDebug(action, actorID)
    local player = localPlayer()
    if not player or type(sendClientCommand) ~= "function" then return false, "client_transport_unavailable" end
    if not Client.CanUsePresenceDebug() then return false, "debug_not_authorized" end
    actorID = tostring(actorID or "")
    if actorID == "" then return false, "actor_id_required" end
    sendClientCommand(player, commandModule(), Client.COMMAND_PRESENCE_DEBUG,
        { action = tostring(action or ""), actorID = actorID })
    Client.InvalidateActorPresentationCache()
    Client.RequestActorsIfDue(0, true)
    return true
end

function Client.IsDebugPresentationEnabled()
    return Client.DebugPresentationEnabled == true and Client.CanUseDebugPresentation()
end

function Client.ListActors(raw)
    local entries = ProjectionClient.List(Client.SOURCE_ID)
    if raw == true then return entries end
    local now = I.nowMs()
    local sourceRevision = ProjectionClient.GetSourceRevision
        and ProjectionClient.GetSourceRevision(Client.SOURCE_ID) or -1
    local cached = Client.ActorPresentationCache
    local refreshMs = math.max(0, tonumber(Client.ACTOR_PRESENTATION_REFRESH_MS) or 500)
    if cached and cached.sourceRevision == sourceRevision and now ~= nil and cached.at ~= nil
        and now >= cached.at and now - cached.at < refreshMs
    then return cached.entries end

    local time = getGameTime and getGameTime() or nil
    local hour = time and time.getWorldAgeHours and time:getWorldAgeHours() or nil
    if hour and Presentation.ProjectActorPosition then
        local projected = {}
        for _, entry in ipairs(entries) do
            local copy = {}
            for key, value in pairs(entry) do copy[key] = value end
            copy.position = Presentation.ProjectActorPosition(entry, hour) or entry.position
            projected[#projected + 1] = copy
        end
        entries = projected
    end
    entries = Presentation.SpreadOverlaps(entries)
    Client.ActorPresentationCache = { sourceRevision = sourceRevision, at = now, entries = entries }
    return entries
end

function Client.InvalidateActorPresentationCache() Client.ActorPresentationCache = nil; return true end
function Client.GetActor(actorID) return ProjectionClient.Get(actorID) end

do local _m = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient_Knowledge"; _m.attach(Client) end

function Client.RequestDiscovery()
    local player = localPlayer()
    if not player or type(sendClientCommand) ~= "function" then return false, "client_transport_unavailable" end
    sendClientCommand(player, commandModule(), Client.COMMAND_DISCOVERY_REQUEST, {})
    Client.LastDiscoveryRequestAt = I.nowMs()
    return true
end

function Client.RequestDiscoveryIfDue(intervalMs, force)
    intervalMs = math.max(0, tonumber(intervalMs) or Client.DEFAULT_DISCOVERY_REFRESH_MS)
    local now = I.nowMs()
    if force ~= true and now ~= nil and Client.LastDiscoveryRequestAt ~= nil
        and now - Client.LastDiscoveryRequestAt < intervalMs
    then return false, "not_due" end
    return Client.RequestDiscovery()
end

function Client.RefreshIfDue(options)
    options = type(options) == "table" and options or {}
    local actorOK, actorReason = Client.RequestActorsIfDue(options.actorIntervalMs, options.force == true)
    local discoveryOK, discoveryReason = Client.RequestDiscoveryIfDue(options.discoveryIntervalMs, options.force == true)
    return {
        actors = actorOK == true, actorReason = actorReason,
        discovery = discoveryOK == true, discoveryReason = discoveryReason,
    }
end

function Client.DiscoveryAction(action, args)
    local player = localPlayer()
    if not player or type(sendClientCommand) ~= "function" then return false, "client_transport_unavailable" end
    sendClientCommand(player, commandModule(), Client.COMMAND_DISCOVERY_ACTION, {
        action = tostring(action or ""), args = type(args) == "table" and args or {},
    })
    return true
end

function Client.GetDiscoverySnapshot() return Client.DiscoverySnapshot end

function Client.FindDiscovery(kind, entityID)
    kind = tostring(kind or "")
    if kind == "settlement" then kind = "community" end
    if kind == "mobile_group" then kind = "group" end
    entityID = tostring(entityID or "")
    for _, entity in ipairs(Client.DiscoverySnapshot.entities or {}) do
        if tostring(entity.kind or "") == kind and tostring(entity.entityID or "") == entityID then
            return entity
        end
    end
    return nil
end

function Client.SetSelected(actorID)
    Client.Selection = Presentation.SelectActor(Client.Selection, actorID)
    return Client.Selection
end

function Client.SetHighlighted(actorID)
    Client.Selection = Presentation.HighlightActor(Client.Selection, actorID)
    return Client.Selection
end

function Client.SetTracked(actorID)
    Client.Selection = Presentation.TrackActor(Client.Selection, actorID)
    return Client.Selection
end

function Client.GetTracked()
    local id = Client.Selection and Client.Selection.trackedActorID
    if id == nil or tostring(id) == "" then return nil end
    local entry = Client.GetActor(id)
    if entry and (entry.sourceID == nil or entry.sourceID == Client.SOURCE_ID) then return entry end
    return nil
end

local function onServerCommand(module, command, args)
    if module ~= commandModule() or command ~= Client.COMMAND_DISCOVERY_SNAPSHOT then return end
    Client.DiscoverySnapshot = type(args) == "table" and args or {}
end

local function requestInitial()
    Client.RequestDiscovery()
end

if Events and Events.OnServerCommand and type(Events.OnServerCommand.Add) == "function" and not Client._serverHook then
    Client._serverHook = true
    Events.OnServerCommand.Add(onServerCommand)
end
if Events and Events.OnGameStart and type(Events.OnGameStart.Add) == "function" and not Client._gameStartHook then
    Client._gameStartHook = true
    Events.OnGameStart.Add(requestInitial)
end
if Events and Events.OnCreatePlayer and type(Events.OnCreatePlayer.Add) == "function" and not Client._createPlayerHook then
    Client._createPlayerHook = true
    Events.OnCreatePlayer.Add(requestInitial)
end

return Client
