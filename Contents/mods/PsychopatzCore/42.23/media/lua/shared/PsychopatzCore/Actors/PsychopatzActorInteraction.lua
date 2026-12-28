-- Unified SP/MP Actor Interaction & Channel Access Seam for PsychopatzCore.
--
-- Single canonical authorization & client-opener bridge for ALL actors across
-- live entities and abstract records, both in-person and over radio:
--   * Core owns neutral lifecycle (not dead/RETIRED), player radio-active +
--     RF EffectiveRange validation, SP/MP PC_Transport routing, and priority
--     dispatch to registered domain policies & client UI openers.
--   * Feature mods (DynamicTrading, ProjectHoomans, future addons) register
--     domain policies (`RegisterPolicy`) and UI openers (`RegisterClientOpener`)
--     without inventing separate ConversationAccessRequest pipelines.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort).

local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local PCUtil = require "PsychopatzCore/Collections/PC_Util"
local RadioDeviceState = require "PsychopatzCore/Radio/PC_RadioDeviceState"

PsychopatzCore = PsychopatzCore or {}
local Interaction = PsychopatzCore.ActorInteraction or {}
PsychopatzCore.ActorInteraction = Interaction

Interaction.SCHEMA_VERSION = 2
Interaction.COMMAND_REQUEST = "ActorInteractionRequest"
Interaction.COMMAND_RESULT = "ActorInteractionResult"
Interaction.MAX_POLICIES = 32
Interaction.MAX_OPENERS = 32
Interaction.MAX_PENDING = 64

Interaction._policies = Interaction._policies or {}
Interaction._openers = Interaction._openers or {}
Interaction._pending = Interaction._pending or {}
Interaction._serial = tonumber(Interaction._serial) or 0
Interaction._serverTransportInstalled = Interaction._serverTransportInstalled == true
Interaction._clientTransportInstalled = Interaction._clientTransportInstalled == true
Interaction.LastResult = Interaction.LastResult or nil

local function sortByPriorityDesc(a, b)
    local pa = tonumber(a.priority) or 50
    local pb = tonumber(b.priority) or 50
    if pa ~= pb then return pa > pb end
    return tostring(a.id) < tostring(b.id)
end

local function countMap(tbl)
    local n = 0
    for _ in pairs(tbl) do n = n + 1 end
    return n
end

local function validID(value)
    return type(value) == "string" and value ~= "" and #value <= 128
end

local function commandModule()
    return (PsychopatzCore and PsychopatzCore.COMMAND_MODULE) or "PsychopatzCore"
end

local function transportModule()
    local t = PsychopatzCore and PsychopatzCore.Transport or nil
    if t then return t end
    local ok, loaded = pcall(require, "PsychopatzCore/Runtime/PC_Transport")
    return (ok and type(loaded) == "table") and loaded or nil
end

local function currentPlayer()
    if type(getSpecificPlayer) == "function" then
        local p = getSpecificPlayer(0)
        if p then return p end
    end
    if type(getPlayer) == "function" then return getPlayer() end
    return nil
end

local function normalizeMedium(raw)
    local m = string.lower(tostring(raw or "in_person"))
    if m == "radio" or m == "remote" then return "radio" end
    if m == "debug" then return "debug" end
    if m == "nearby" or m == "physical" or m == "world" or m == "live" or m == "map" then
        return m
    end
    return "in_person"
end

-- ============================================================================
-- Preserved v1 Pure Helpers (used by existing Core actor interaction tests)
-- ============================================================================
function Interaction.BuildNearbyConversation(entry, viewerKey, distance)
    if type(entry) ~= "table" or not Util.text(entry.actorID, nil) then
        return nil, "map_entry_required"
    end
    if not entry.capabilities or entry.capabilities.talk ~= true then
        return nil, "conversation_unavailable"
    end
    return {
        schemaVersion = 1,
        requestID = "talk:" .. entry.actorID .. ":"
            .. tostring(Util.hash(tostring(viewerKey or "anonymous")
                .. ":" .. tostring(entry.revision or 0))),
        actorID = entry.actorID,
        viewerKey = Util.text(viewerKey, nil),
        action = "talk",
        distance = tonumber(distance) or 0,
        provider = entry.provider,
        lifecycleRevision = entry.lifecycleRevision,
        socialRevision = entry.socialRevision,
        relationshipRevision = entry.relationshipRevision,
    }
end

function Interaction.AuthorizeConversation(request, entry, context)
    context = type(context) == "table" and context or {}
    if type(request) ~= "table" or type(entry) ~= "table" then
        return false, "interaction_required"
    end
    if request.actorID ~= entry.actorID or request.action ~= "talk" then
        return false, "interaction_target_mismatch"
    end
    if context.authority ~= "server" then
        return false, "server_authority_required"
    end
    if type(context.registry) == "table"
        and type(context.registry.ProjectIdentity) == "function"
    then
        local proj = context.registry:ProjectIdentity(request.actorID)
        if not proj or proj.status ~= "LIVE" then
            return false, (proj and proj.status == "RETIRED")
                and "actor_retired" or "actor_forgotten"
        end
        if request.lifecycleRevision ~= nil
            and tonumber(request.lifecycleRevision) ~= tonumber(proj.lifecycleRevision)
        then
            return false, "lifecycle_revision_conflict"
        end
    end
    if entry.capabilities.talk ~= true then
        return false, "conversation_unavailable"
    end
    local radius = math.max(0, tonumber(context.maxDistance) or 4)
    if tonumber(request.distance) and request.distance > radius then
        return false, "actor_not_nearby"
    end
    return true, {
        requestID = request.requestID,
        actorID = entry.actorID,
        action = "talk",
        authorized = true,
    }
end

-- ============================================================================
-- Unified Pluggable Policy & Client Opener Registries
-- ============================================================================
function Interaction.RegisterPolicy(id, spec)
    if not validID(id) or type(spec) ~= "table"
        or type(spec.matches) ~= "function"
        or type(spec.validate) ~= "function"
    then
        return false, "invalid_interaction_policy"
    end
    if not Interaction._policies[id] and countMap(Interaction._policies) >= Interaction.MAX_POLICIES then
        return false, "interaction_policy_capacity"
    end
    Interaction._policies[id] = {
        id = id,
        ownerMod = tostring(spec.ownerMod or "PsychopatzCore"),
        priority = math.floor(tonumber(spec.priority) or 50),
        requirePlayerRadio = spec.requirePlayerRadio ~= false,
        enforceRadioRange = spec.enforceRadioRange == true,
        matches = spec.matches,
        validate = spec.validate,
        resolvePosition = type(spec.resolvePosition) == "function" and spec.resolvePosition or nil,
        onAuthorized = type(spec.onAuthorized) == "function" and spec.onAuthorized or nil,
    }
    Interaction.InstallServerTransport()
    return true, "registered"
end

function Interaction.UnregisterPolicy(id)
    id = tostring(id or "")
    if not Interaction._policies[id] then return false end
    Interaction._policies[id] = nil
    return true
end

function Interaction.ListPolicies()
    local out = {}
    for _, p in pairs(Interaction._policies) do out[#out + 1] = p end
    PCUtil.sort(out, sortByPriorityDesc)
    return out
end

function Interaction.RegisterClientOpener(id, spec)
    if not validID(id) or type(spec) ~= "table"
        or type(spec.matches) ~= "function"
        or type(spec.open) ~= "function"
    then
        return false, "invalid_interaction_opener"
    end
    if not Interaction._openers[id] and countMap(Interaction._openers) >= Interaction.MAX_OPENERS then
        return false, "interaction_opener_capacity"
    end
    Interaction._openers[id] = {
        id = id,
        ownerMod = tostring(spec.ownerMod or "PsychopatzCore"),
        priority = math.floor(tonumber(spec.priority) or 50),
        matches = spec.matches,
        open = spec.open,
    }
    Interaction.InstallClientTransport()
    return true, "registered"
end

function Interaction.UnregisterClientOpener(id)
    id = tostring(id or "")
    if not Interaction._openers[id] then return false end
    Interaction._openers[id] = nil
    return true
end

function Interaction.ListClientOpeners()
    local out = {}
    for _, o in pairs(Interaction._openers) do out[#out + 1] = o end
    PCUtil.sort(out, sortByPriorityDesc)
    return out
end

-- ============================================================================
-- Server-Authoritative Validation & Dispatch (SP Loopback + MP Identical)
-- ============================================================================
function Interaction.EvaluateServerRequest(player, args)
    args = type(args) == "table" and args or {}
    local requestID = tostring(args.requestID or "")
    local domain = args.domain and tostring(args.domain) or nil
    local targetID = tostring(args.targetID or args.traderID or args.actorID or args.npcID or "")
    local actorID = tostring(args.actorID or args.npcID or "")
    local action = tostring(args.action or "talk")
    local medium = normalizeMedium(args.medium or args.mode)

    local baseResult = {
        requestID = requestID,
        domain = domain,
        targetID = targetID,
        actorID = actorID ~= "" and actorID or nil,
        action = action,
        medium = medium,
        channelFreqKhz = tonumber(args.channelFreqKhz),
        accepted = false,
        reason = "interaction_policy_not_found",
    }

    if targetID == "" and actorID == "" then
        baseResult.reason = "interaction_target_required"
        return baseResult
    end

    -- Core actor lifecycle guard when the actor exists in Core's DefaultRegistry.
    local actors = PsychopatzCore and PsychopatzCore.Actors or nil
    local reg = actors and actors.DefaultRegistry or nil
    if actorID ~= "" and reg and type(reg.GetLifecycleState) == "function" then
        local life = reg:GetLifecycleState(actorID)
        if life == "RETIRED" then
            baseResult.reason = "actor_retired"
            return baseResult
        end
    end

    local policies = Interaction.ListPolicies()
    local matchedPolicy = nil
    local matchMeta = nil
    for i = 1, #policies do
        local pol = policies[i]
        local okM, isMatch, meta = pcall(pol.matches, args, player)
        if okM and isMatch == true then
            matchedPolicy = pol
            matchMeta = meta
            break
        end
    end
    if not matchedPolicy then
        return baseResult
    end

    baseResult.policyID = matchedPolicy.id
    if baseResult.domain == nil then
        baseResult.domain = matchedPolicy.id
    end

    -- Shared Core radio baseline check (identical across all mods & live/abstract actors).
    local radioDevice = nil
    local radioRange = nil
    if medium == "radio" and matchedPolicy.requirePlayerRadio then
        radioDevice = RadioDeviceState.FindActivePlayerDevice(player)
        if not radioDevice then
            baseResult.reason = "radio_required"
            return baseResult
        end
        radioRange = RadioDeviceState.EffectiveRange(radioDevice, player)
        if matchedPolicy.enforceRadioRange and type(matchedPolicy.resolvePosition) == "function" then
            local okPos, pos = pcall(matchedPolicy.resolvePosition, args, player, matchMeta)
            if okPos and type(pos) == "table" and tonumber(pos.x) and tonumber(pos.y) then
                local inRange, dist, effRange = RadioDeviceState.IsWithinEffectiveRange(
                    player, pos.x, pos.y, radioDevice
                )
                baseResult.distance = dist
                baseResult.effectiveRange = effRange
                if not inRange then
                    baseResult.reason = "radio_out_of_range"
                    return baseResult
                end
            end
        end
    end

    local okV, accepted, reasonOrData, extra = pcall(matchedPolicy.validate, player, args, {
        matchMeta = matchMeta,
        radioDevice = radioDevice,
        effectiveRange = radioRange,
        medium = medium,
        action = action,
    })
    if not okV then
        baseResult.reason = "interaction_policy_error"
        return baseResult
    end

    if accepted ~= true then
        baseResult.accepted = false
        baseResult.reason = tostring(reasonOrData or "interaction_denied")
        if type(extra) == "table" then
            baseResult.policyData = extra
        end
        return baseResult
    end

    local policyData = type(reasonOrData) == "table" and reasonOrData
        or (type(extra) == "table" and extra or {})
    baseResult.accepted = true
    baseResult.reason = type(reasonOrData) == "string" and reasonOrData or "authorized"
    baseResult.actorID = tostring(policyData.actorID or baseResult.actorID or "")
    if baseResult.actorID == "" then baseResult.actorID = nil end
    baseResult.targetID = tostring(policyData.targetID or baseResult.targetID or "")
    baseResult.providerState = policyData.providerState
    baseResult.provider = policyData.provider
    baseResult.displayName = policyData.displayName
    baseResult.policyData = policyData

    if type(matchedPolicy.onAuthorized) == "function" then
        pcall(matchedPolicy.onAuthorized, player, args, baseResult)
    end
    return baseResult
end

function Interaction.HandleServerRequest(player, args)
    local result = Interaction.EvaluateServerRequest(player, args)
    local transport = transportModule()
    if transport and type(transport.SendToClient) == "function" then
        transport.SendToClient(player, commandModule(), Interaction.COMMAND_RESULT, result, {
            immediate = not transport.HasTickLoop(),
        })
    end
    return result
end

-- ============================================================================
-- Client Request & Result Handling
-- ============================================================================
function Interaction.Request(spec)
    if type(spec) ~= "table" then return false, "interaction_spec_required" end
    Interaction.InstallClientTransport()
    Interaction._serial = (tonumber(Interaction._serial) or 0) + 1
    local requestID = tostring(spec.requestID
        or ("pc_ix:" .. tostring(Interaction._serial) .. ":" .. tostring(spec.targetID or spec.actorID or "x")))

    if countMap(Interaction._pending) >= Interaction.MAX_PENDING then
        Interaction._pending = {}
    end
    Interaction._pending[requestID] = {
        requestID = requestID,
        domain = spec.domain,
        targetID = spec.targetID,
        actorID = spec.actorID,
        action = spec.action or "talk",
        medium = normalizeMedium(spec.medium or spec.mode),
        displayName = spec.displayName,
        channelFreqKhz = tonumber(spec.channelFreqKhz),
        signalInfo = spec.signalInfo,
        options = spec.options,
        onResult = type(spec.onResult) == "function" and spec.onResult or nil,
    }

    local payload = {
        requestID = requestID,
        domain = spec.domain,
        targetID = spec.targetID,
        traderID = spec.traderID,
        actorID = spec.actorID,
        npcID = spec.npcID,
        action = spec.action or "talk",
        medium = normalizeMedium(spec.medium or spec.mode),
        mode = spec.mode,
        channelFreqKhz = tonumber(spec.channelFreqKhz),
        extra = spec.extra,
    }
    local transport = transportModule()
    if transport and type(transport.SendToAuthority) == "function" then
        local ok, reason = transport.SendToAuthority(
            commandModule(),
            Interaction.COMMAND_REQUEST,
            payload,
            spec.player or currentPlayer(),
            { immediate = not transport.HasTickLoop() }
        )
        if not ok then
            Interaction._pending[requestID] = nil
            return false, reason
        end
        return true, requestID
    end
    Interaction._pending[requestID] = nil
    return false, "transport_unavailable"
end

function Interaction.HandleClientResult(args)
    args = type(args) == "table" and args or {}
    local requestID = tostring(args.requestID or "")
    local pending = requestID ~= "" and Interaction._pending[requestID] or nil
    if requestID ~= "" then
        Interaction._pending[requestID] = nil
    end

    local outcome = {
        accepted = args.accepted == true,
        reason = args.reason,
        requestID = requestID,
        domain = args.domain or (pending and pending.domain),
        policyID = args.policyID,
        targetID = args.targetID or (pending and pending.targetID),
        actorID = args.actorID or (pending and pending.actorID),
        action = args.action or (pending and pending.action) or "talk",
        medium = normalizeMedium(args.medium or (pending and pending.medium)),
        channelFreqKhz = tonumber(args.channelFreqKhz) or (pending and pending.channelFreqKhz),
        signalInfo = pending and pending.signalInfo or nil,
        displayName = args.displayName or (pending and pending.displayName),
        provider = args.provider,
        providerState = args.providerState,
        policyData = args.policyData,
        options = pending and pending.options or nil,
        opened = false,
        view = nil,
    }

    if outcome.accepted then
        local openers = Interaction.ListClientOpeners()
        for i = 1, #openers do
            local opener = openers[i]
            local okM, isMatch = pcall(opener.matches, outcome)
            if okM and isMatch == true then
                local okO, viewOrBool, openReason = pcall(opener.open, outcome)
                if okO and viewOrBool then
                    outcome.opened = true
                    outcome.view = viewOrBool
                    outcome.openReason = openReason or "opened"
                else
                    local reasonStr = tostring(openReason or viewOrBool or "open_failed")
                    outcome.opened = false
                    outcome.openReason = reasonStr
                    if string.sub(reasonStr, -8) == "_pending" then
                        outcome.pending = true
                    end
                end
                break
            end
        end
    end

    Interaction.LastResult = outcome
    if not outcome.accepted or (not outcome.opened and outcome.pending ~= true) then
        local errReason = tostring((not outcome.accepted and outcome.reason)
            or outcome.openReason or "unavailable")
        print("[PsychopatzCore][ActorInteraction][WARN] target="
            .. tostring(outcome.targetID or outcome.actorID)
            .. " domain=" .. tostring(outcome.domain)
            .. " accepted=" .. tostring(outcome.accepted)
            .. " opened=" .. tostring(outcome.opened)
            .. " reason=" .. errReason)
        if outcome.medium == "radio" then
            local radioOS = PsychopatzCore and PsychopatzCore.RadioOS or nil
            local win = radioOS and type(radioOS.GetOpenWindow) == "function"
                and radioOS.GetOpenWindow(0) or nil
            if win and type(win.showToast) == "function" then
                local toast = errReason == "radio_out_of_range" and "OUT OF RANGE"
                    or errReason == "radio_required" and "RADIO OFF"
                    or errReason == "npc_radio_missing" and "NO RADIO ON TARGET"
                    or errReason == "actor_retired" and "SIGNAL LOST"
                    or "NO ANSWER"
                pcall(win.showToast, win, toast, 2000)
            end
        end
    end
    if pending and type(pending.onResult) == "function" then
        pcall(pending.onResult, outcome)
    end
    return outcome
end

function Interaction.InstallServerTransport()
    if Interaction._serverTransportInstalled then return true end
    local role = PsychopatzCore and PsychopatzCore.RuntimeRole or nil
    if role and type(role.AllowsServerCode) == "function" and not role.AllowsServerCode() then
        return false
    end
    local transport = transportModule()
    if not transport or type(transport.RegisterServerHandler) ~= "function" then
        return false
    end
    transport.RegisterServerHandler(commandModule(), Interaction.COMMAND_REQUEST, function(player, args)
        Interaction.HandleServerRequest(player, args)
    end)
    Interaction._serverTransportInstalled = true
    return true
end

function Interaction.InstallClientTransport()
    if Interaction._clientTransportInstalled then return true end
    local role = PsychopatzCore and PsychopatzCore.RuntimeRole or nil
    if role and type(role.AllowsClientCode) == "function" and not role.AllowsClientCode() then
        return false
    end
    local transport = transportModule()
    if not transport or type(transport.RegisterClientHandler) ~= "function" then
        return false
    end
    transport.RegisterClientHandler(commandModule(), Interaction.COMMAND_RESULT, function(args)
        Interaction.HandleClientResult(args)
    end)
    Interaction._clientTransportInstalled = true
    return true
end

function Interaction.ResetForTests()
    Interaction._policies = {}
    Interaction._openers = {}
    Interaction._pending = {}
    Interaction._serial = 0
    Interaction.LastResult = nil
    Interaction._serverTransportInstalled = false
    Interaction._clientTransportInstalled = false
    return true
end

return Interaction
