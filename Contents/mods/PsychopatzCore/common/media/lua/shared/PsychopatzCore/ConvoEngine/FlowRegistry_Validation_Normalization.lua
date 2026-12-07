-- ConvoEngine: hand-written
-- Dialogue-flow node normalization.
-- Kahlua2 / Lua 5.1 safe.
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Registry = PsychopatzCore.ConvoEngine.FlowRegistry
local Offers = PsychopatzCore.ConvoEngine.Offer
    or require "PsychopatzCore/ConvoEngine/Offer"
local Primitives = require
    "PsychopatzCore/ConvoEngine/FlowRegistry_Validation_Primitives"

local stringValue = Primitives.StringValue
local frameKey = Primitives.FrameKey
local normalizeFrame = Primitives.NormalizeFrame
local normalizeTransition = Primitives.NormalizeTransition
local normalizeSlots = Primitives.NormalizeSlots
local normalizeNodeList = Primitives.NormalizeNodeList
local normalizeAction = Primitives.NormalizeAction
local normalizeGate = Primitives.NormalizeGate

local function normalizeNode(nodeID, node, nodes)
    if type(node) ~= "table" then
        return nil, "node_must_be_object:" .. tostring(nodeID)
    end
    local output = {
        id = nodeID,
        terminal = node.terminal == true,
        responsePool = stringValue(node.responsePool),
        responseTemplate = stringValue(node.responseTemplate),
    }
    local requiredSlots, requiredSlotsReason = normalizeNodeList(
        node.requiredSlots, "node_required_slots"
    )
    if node.requiredSlots ~= nil and not requiredSlots then
        return nil, requiredSlotsReason .. ":" .. tostring(nodeID)
    end
    local sourceFactRefs, sourceFactRefsReason = normalizeNodeList(
        node.sourceFactRefs, "node_source_fact_refs"
    )
    if node.sourceFactRefs ~= nil and not sourceFactRefs then
        return nil, sourceFactRefsReason .. ":" .. tostring(nodeID)
    end
    output.requiredSlots = requiredSlots
    output.sourceFactRefs = sourceFactRefs
    local pendingKind = stringValue(node.pendingKind)
    if node.pendingKind ~= nil and (not pendingKind or #pendingKind > 32) then
        return nil, "node_pending_kind_invalid:" .. tostring(nodeID)
    end
    output.pendingKind = pendingKind
    local gate, reason = normalizeGate(node.gate, "node_gate")
    if node.gate ~= nil and not gate then return nil, reason end
    output.gate = gate
    local slots
    slots, reason = normalizeSlots(node.slots, "node_slots")
    if not slots then return nil, reason .. ":" .. tostring(nodeID) end
    output.slots = slots

    local offers, offersReason = Offers.NormalizeList(
        node.branchOffers, "node_branch_offers", Registry.MAX_OFFERS
    )
    if node.branchOffers ~= nil and not offers then
        return nil, offersReason .. ":" .. tostring(nodeID)
    end
    output.branchOffers = offers

    local action, actionReason = normalizeAction(
        node.action, nodes, "node_action"
    )
    if node.action ~= nil and not action then return nil, actionReason end
    output.action = action

    if node.accepts ~= nil then
        if type(node.accepts) ~= "table" then
            return nil, "node_accepts_must_be_array:" .. tostring(nodeID)
        end
        if #node.accepts > Registry.MAX_ACCEPTS then
            return nil, "node_accept_limit:" .. tostring(nodeID)
        end
        output.accepts = {}
        local seen = {}
        local index
        local frame
        local key
        for index = 1, #node.accepts do
            frame, reason = normalizeFrame(
                node.accepts[index], "node_accept_frame"
            )
            if not frame then return nil, reason .. ":" .. tostring(nodeID) end
            key = frameKey(frame)
            if seen[key] then
                return nil, "duplicate_node_transition:" .. tostring(nodeID)
            end
            seen[key] = true
            output.accepts[#output.accepts + 1] = frame
        end
    else
        output.accepts = {}
    end

    if node.choiceTargets ~= nil then
        if type(node.choiceTargets) ~= "table" then
            return nil, "node_choice_targets_must_be_object:" .. tostring(nodeID)
        end
        output.choiceTargets = {}
        for choiceID, rawTarget in pairs(node.choiceTargets) do
            local t, tReason = normalizeTransition(rawTarget, nodes, "node_choice_target")
            if not t then return nil, tReason .. ":" .. tostring(choiceID) end
            output.choiceTargets[tostring(choiceID)] = t
        end
    end

    local fields = {
        "next", "onMatch", "onUnrelated", "onRefuse",
        "onClarify", "onPass", "onFail", "onUnknown",
    }
    local index
    local field
    local target
    for index = 1, #fields do
        field = fields[index]
        target, reason = normalizeTransition(
            node[field], nodes, "node_" .. field
        )
        if node[field] ~= nil and not target then
            return nil, reason .. ":" .. tostring(nodeID)
        end
        output[field] = target
    end
    if not output.terminal and #output.accepts == 0 and not output.gate then
        return nil, "nonterminal_node_requires_accepts:" .. tostring(nodeID)
    end
    if not output.terminal
        and not output.next and not output.onMatch
        and not output.onUnrelated and not output.onRefuse
        and not output.onPass and not output.onFail
        and not output.onUnknown
        and not output.action
    then
        return nil, "nonterminal_node_requires_transition:" .. tostring(nodeID)
    end
    return output
end

return {
    StringValue = stringValue,
    NormalizeFrame = normalizeFrame,
    NormalizeNode = normalizeNode,
    SpecialTargets = Primitives.SpecialTargets,
}
