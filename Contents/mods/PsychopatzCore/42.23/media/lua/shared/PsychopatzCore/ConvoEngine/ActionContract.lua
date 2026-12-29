-- Core-owned ConvoEngine registered semantic action contract & result boundary.
-- Uses PC_RingCache.NewMap(MAX_INSTANCES) for O(1) bounded instance eviction (L5).
-- Kahlua2-safe Lua 5.1; <= 280 LOC (sanitization/projection in ActionContract_Projection.lua).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local PC_RingCache = require "PsychopatzCore/Collections/PC_RingCache"
local Projection = require "PsychopatzCore/ConvoEngine/ActionContract_Projection"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Semantics = PsychopatzCore.ConvoEngine.NLU
local ConvoEngine = PsychopatzCore.ConvoEngine
local IR = Semantics.IR or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticIR"

local ActionContract = ConvoEngine.ActionContract or {}
ConvoEngine.ActionContract = ActionContract

ActionContract.VERSION = 2
ActionContract.MAX_DATA_KEYS = 16
ActionContract.MAX_AFFECTED = 16
ActionContract.MAX_INSTANCES = 128

ActionContract.MODES = { sync = true, request_response = true, long_running = true }
ActionContract.TERMINAL_OUTCOMES = { completed = true, rejected = true, failed = true }
ActionContract.DEFAULT_OUTCOME_MAP = {
    pending = "pending", network_queued = "queued", queued = "queued",
    accepted = "accepted", completed = "completed", rejected = "rejected", failed = "failed",
}

ActionContract.Contracts = ActionContract.Contracts or {}
ActionContract.Adapters = ActionContract.Adapters or {}
ActionContract.InstanceRing = ActionContract.InstanceRing or PC_RingCache.NewMap(ActionContract.MAX_INSTANCES)
ActionContract.Instances = ActionContract.InstanceRing.map
ActionContract.ExchangeIndex = ActionContract.ExchangeIndex or {}
ActionContract.Sequence = ActionContract.Sequence or 0

local function storeInstance(instance)
    local reqID = tostring(instance.requestID)
    local evictK, evictV = ActionContract.InstanceRing:Put(reqID, instance)
    if evictK and type(evictV) == "table" and evictV.exchangeKey then
        ActionContract.ExchangeIndex[tostring(evictV.exchangeKey)] = nil
    end
    if instance.exchangeKey then
        ActionContract.ExchangeIndex[tostring(instance.exchangeKey)] = instance
    end
end

function ActionContract.Clear()
    ActionContract.Contracts = {}
    ActionContract.Adapters = {}
    ActionContract.InstanceRing:Clear()
    ActionContract.Instances = ActionContract.InstanceRing.map
    ActionContract.ExchangeIndex = {}
    ActionContract.Sequence = 0
end

function ActionContract.Register(contractDef, adapterFn)
    if type(contractDef) ~= "table" or type(contractDef.id) ~= "string" or contractDef.id == "" then
        return false, "action_contract_id_invalid"
    end
    if type(adapterFn) ~= "function" then return false, "action_contract_adapter_invalid" end
    local mode = tostring(contractDef.mode or "sync")
    if not ActionContract.MODES[mode] then return false, "action_contract_mode_invalid" end
    local stored = {
        id = contractDef.id,
        capability = contractDef.capability,
        mode = mode,
        inputs = type(contractDef.inputs) == "table" and Projection.SanitizeValue(contractDef.inputs, 0) or {},
        resultSchema = type(contractDef.result) == "table" and Projection.SanitizeValue(contractDef.result, 0)
            or (type(contractDef.resultSchema) == "table" and Projection.SanitizeValue(contractDef.resultSchema, 0) or {}),
        outcomeMap = type(contractDef.outcomeMap) == "table" and Projection.SanitizeValue(contractDef.outcomeMap, 0)
            or Projection.CloneShallow(ActionContract.DEFAULT_OUTCOME_MAP),
        defaultOutcome = contractDef.defaultOutcome,
    }
    ActionContract.Contracts[contractDef.id] = stored
    ActionContract.Adapters[contractDef.id] = adapterFn
    return true, stored
end

function ActionContract.Get(id)
    return ActionContract.Contracts[tostring(id or "")]
end

function ActionContract.List()
    local ids = {}
    for k in pairs(ActionContract.Contracts) do ids[#ids + 1] = tostring(k) end
    PC_Util.sort(ids)
    return ids
end

function ActionContract.ProjectResult(contractOrID, rawResult, requestID, _options)
    return Projection.ProjectResult(ActionContract, contractOrID, rawResult, requestID)
end

function ActionContract.Execute(executeSpecOrID, context, options)
    options = type(options) == "table" and options or {}
    context = type(context) == "table" and context or {}
    if options.discoveryOnly == true then
        return {
            accepted = false, outcome = "rejected", reason = "action_execution_forbidden_in_discovery", duplicate = false,
            result = ActionContract.ProjectResult(nil, { accepted = false, status = "rejected", reason = "action_execution_forbidden_in_discovery" }, ""),
        }
    end

    local spec = type(executeSpecOrID) == "table" and executeSpecOrID or { use = tostring(executeSpecOrID or "") }
    local actionID = tostring(spec.use or "")
    local contract = ActionContract.Get(actionID)
    local adapter = ActionContract.Adapters[actionID]
    if not contract or type(adapter) ~= "function" then
        local proj = ActionContract.ProjectResult(nil, { accepted = false, status = "failed", reason = "action_contract_not_registered" }, options.requestID or context.requestID or "")
        return { accepted = false, outcome = proj.outcome, reason = "action_contract_not_registered", duplicate = false, result = proj }
    end

    if contract.capability and type(context.capability) == "table" and context.capability[contract.capability] == false then
        local proj = ActionContract.ProjectResult(contract, { accepted = false, status = "rejected", reason = "capability_denied" }, options.requestID or context.requestID or "")
        return { accepted = false, outcome = proj.outcome, reason = "capability_denied", duplicate = false, result = proj }
    end

    local exchangeKey = options.exchangeID or context.exchangeID
    if not exchangeKey and type(spec.idempotencyKey) == "string" then
        exchangeKey = Projection.ResolveWithValue(IR, spec.idempotencyKey, context)
    end
    if exchangeKey ~= nil and options.allowRetry ~= true then
        local existing = ActionContract.ExchangeIndex[tostring(exchangeKey)]
        if existing then
            return {
                accepted = existing.result and existing.result.accepted == true,
                outcome = existing.outcome, requestID = existing.requestID,
                duplicate = true, stale = true, reason = "duplicate_exchange_execution",
                result = existing.result, instance = existing,
            }
        end
    end

    local resolvedArgs = {}
    for k, v in pairs(type(spec.with) == "table" and spec.with or {}) do
        resolvedArgs[k] = Projection.ResolveWithValue(IR, v, context)
    end
    for inputName, inputSpec in pairs(contract.inputs or {}) do
        local isTbl = type(inputSpec) == "table"
        local expectedType = isTbl and inputSpec.type or inputSpec
        if resolvedArgs[inputName] == nil and isTbl and inputSpec.source ~= nil then
            resolvedArgs[inputName] = Projection.ResolveContextPath(IR, context, inputSpec.source)
        end
        if isTbl and inputSpec.required == true and resolvedArgs[inputName] == nil then
            local proj = ActionContract.ProjectResult(contract, { accepted = false, status = "rejected", reason = "missing_required_input:" .. tostring(inputName) }, options.requestID or context.requestID or "")
            return { accepted = false, outcome = proj.outcome, reason = proj.reason, duplicate = false, result = proj }
        end
        if resolvedArgs[inputName] ~= nil and not Projection.MatchesInputType(resolvedArgs[inputName], expectedType) then
            local proj = ActionContract.ProjectResult(contract, { accepted = false, status = "rejected", reason = "invalid_input_type:" .. tostring(inputName) }, options.requestID or context.requestID or "")
            return { accepted = false, outcome = proj.outcome, reason = proj.reason, duplicate = false, result = proj }
        end
    end

    ActionContract.Sequence = ActionContract.Sequence + 1
    local requestID = tostring(options.requestID or context.requestID or ("convo_act_" .. actionID .. "_" .. tostring(ActionContract.Sequence)))
    local instance = {
        requestID = requestID, exchangeKey = exchangeKey and tostring(exchangeKey) or nil,
        contractID = actionID, mode = contract.mode, outcome = "pending", status = "pending",
        dispatchCount = 1, terminal = false, seenPhases = {},
    }
    storeInstance(instance)

    local ok, rawResult = pcall(adapter, resolvedArgs, context, {
        requestID = requestID, exchangeKey = instance.exchangeKey, contract = contract,
    })
    if not ok then rawResult = { accepted = false, status = "failed", reason = "action_adapter_error" } end

    local projected = ActionContract.ProjectResult(contract, rawResult, requestID, options)
    instance.status, instance.outcome, instance.result = projected.status, projected.outcome, projected
    instance.seenPhases[projected.outcome] = true
    if ActionContract.TERMINAL_OUTCOMES[projected.outcome]
        or (contract.mode == "sync" and (projected.outcome == "accepted" or projected.outcome == "queued"))
    then
        instance.terminal = true
    end
    return {
        accepted = projected.accepted, outcome = projected.outcome, reason = projected.reason,
        requestID = requestID, duplicate = false, result = projected, instance = instance,
    }
end

function ActionContract.CompleteAsync(requestID, rawResult, options)
    options = type(options) == "table" and options or {}
    local reqKey = tostring(requestID or "")
    if reqKey == "" then return { accepted = false, stale = true, duplicate = false, reason = "request_id_missing" } end
    local instance = ActionContract.InstanceRing:Get(reqKey)
    if not instance then return { accepted = false, stale = true, duplicate = false, reason = "unknown_or_expired_request" } end
    if instance.terminal == true then
        return { accepted = false, stale = true, duplicate = true, reason = "duplicate_or_terminal_result", outcome = instance.outcome, result = instance.result }
    end

    local contract = ActionContract.Get(instance.contractID)
    local projected = ActionContract.ProjectResult(contract, rawResult, reqKey, options)
    if instance.seenPhases[projected.outcome] == true then
        return { accepted = false, stale = true, duplicate = true, reason = "duplicate_outcome_phase", outcome = instance.outcome, result = instance.result }
    end
    if (instance.outcome == "queued" or instance.outcome == "accepted") and projected.outcome == "pending" then
        return { accepted = false, stale = true, duplicate = false, reason = "stale_pending_after_admission", outcome = instance.outcome, result = instance.result }
    end

    instance.status, instance.outcome, instance.result = projected.status, projected.outcome, projected
    instance.seenPhases[projected.outcome] = true
    if ActionContract.TERMINAL_OUTCOMES[projected.outcome] then instance.terminal = true end
    return {
        accepted = true, duplicate = false, stale = false, requestID = reqKey,
        outcome = projected.outcome, result = projected, instance = instance,
    }
end

return ActionContract
