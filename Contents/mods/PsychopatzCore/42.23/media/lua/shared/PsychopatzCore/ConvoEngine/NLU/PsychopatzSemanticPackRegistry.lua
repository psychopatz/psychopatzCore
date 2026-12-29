-- Generic Semantic Pack and Action Provider Registry for PsychopatzCore.
-- Core owns the generic registry and capability gating; adopting mods
-- (DynamicTrading, ProjectHoomans) register modular semantic packs and action
-- providers without cross-mod dependencies. Zero-copy Peek* for hot paths.
-- Kahlua2-safe Lua 5.1; <= 300 LOC (pack lifecycle in PsychopatzSemanticPackRegistry_Packs.lua).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"
local Flow = require "PsychopatzCore/ConvoEngine/DialogueFlow"
local PacksSlice = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticPackRegistry_Packs"

local function compareByOrderThenId(left, right)
    if left.order ~= right.order then
        return (left.order or 0) < (right.order or 0)
    end
    return tostring(left.id) < tostring(right.id)
end

local function compareByPriorityDescThenId(left, right)
    if left.priority ~= right.priority then
        return (left.priority or 0) > (right.priority or 0)
    end
    return tostring(left.id) < tostring(right.id)
end

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local PackRegistry = PsychopatzCore.ConvoEngine.NLU.PackRegistry or {}
PsychopatzCore.ConvoEngine.NLU.PackRegistry = PackRegistry

PackRegistry.Packs = PackRegistry.Packs or {}
PackRegistry.ActionProviders = PackRegistry.ActionProviders or {}
PackRegistry.DialogueBlocks = PackRegistry.DialogueBlocks or {}
PackRegistry.Revision = PackRegistry.Revision or 0

local _cachedProviders = nil
local _cachedProvidersRev = -1
local _cachedBlocks = nil
local _cachedBlocksRev = -1

local function bumpRevision()
    PackRegistry.Revision = (PackRegistry.Revision or 0) + 1
    _cachedProviders = nil
    _cachedBlocks = nil
end

function PackRegistry.Reset()
    PackRegistry.Packs = {}
    PackRegistry.ActionProviders = {}
    PackRegistry.DialogueBlocks = {}
    bumpRevision()
end

function PackRegistry.GetRevision()
    return PackRegistry.Revision or 0
end

local function hasCapability(capabilities, capabilityID)
    if not capabilityID or capabilityID == "" then return true end
    if type(capabilities) ~= "table" then return false end
    if capabilities[capabilityID] == true then return true end
    local low = string.lower(tostring(capabilityID))
    return capabilities[low] == true
end

function PackRegistry.RegisterActionProvider(providerSpec)
    if type(providerSpec) ~= "table" then return nil, "action_provider_spec_required" end
    local id = providerSpec.id
    if type(id) ~= "string" or id == "" then return nil, "action_provider_id_required" end
    if type(providerSpec.collect) ~= "function" then return nil, "action_provider_collect_required" end

    local provider = {
        id = id,
        ownerModID = providerSpec.ownerModID or "core",
        sourceKind = providerSpec.sourceKind or "generic",
        capabilityRequired = providerSpec.capabilityRequired,
        order = tonumber(providerSpec.order) or 50,
        collect = providerSpec.collect,
        metadata = Util.clone(providerSpec.metadata or {}),
        packID = providerSpec.packID,
    }
    PackRegistry.ActionProviders[id] = provider
    bumpRevision()
    return Util.clone(provider)
end

function PackRegistry.UnregisterActionProvider(providerID)
    if not PackRegistry.ActionProviders[providerID] then return false, "action_provider_not_found" end
    PackRegistry.ActionProviders[providerID] = nil
    bumpRevision()
    return true
end

-- Zero-copy read-only lookup for hot internal paths.
function PackRegistry.PeekActionProvider(providerID)
    return PackRegistry.ActionProviders[providerID]
end

function PackRegistry.GetActionProvider(providerID)
    local provider = PackRegistry.ActionProviders[providerID]
    return provider and Util.clone(provider) or nil
end

function PackRegistry.PeekActionProviders()
    if _cachedProviders and _cachedProvidersRev == PackRegistry.Revision then
        return _cachedProviders
    end
    local output = {}
    for _, provider in pairs(PackRegistry.ActionProviders) do
        output[#output + 1] = provider
    end
    if #output > 1 then PC_Util.sort(output, compareByOrderThenId) end
    _cachedProviders = output
    _cachedProvidersRev = PackRegistry.Revision
    return output
end

function PackRegistry.ListActionProviders()
    local peeked = PackRegistry.PeekActionProviders()
    local output = {}
    for i = 1, #peeked do output[i] = Util.clone(peeked[i]) end
    return output
end

function PackRegistry.CollectActions(context, options)
    context = type(context) == "table" and context or {}
    options = type(options) == "table" and options or {}

    local capabilities = context.capabilities or options.capabilities
    local choices = {}
    local seenIDs = {}

    local providers = PackRegistry.PeekActionProviders()
    for i = 1, #providers do
        local provider = providers[i]
        local allowed = true
        if provider.capabilityRequired then
            if capabilities ~= nil then
                allowed = hasCapability(capabilities, provider.capabilityRequired)
            elseif options.strictCapabilities == true then
                allowed = false
            end
        end

        if allowed then
            local ok, collected = PC_Util.safeBoundary("PackRegistry.CollectActions:" .. provider.id, provider.collect, context)
            if ok and type(collected) == "table" then
                for j = 1, #collected do
                    local choice = collected[j]
                    if type(choice) == "table" and choice.id then
                        local choiceAllowed = true
                        local choiceCap = choice.capabilityRequired or provider.capabilityRequired
                        if choiceCap then
                            if capabilities ~= nil then
                                choiceAllowed = hasCapability(capabilities, choiceCap)
                            elseif options.strictCapabilities == true then
                                choiceAllowed = false
                            end
                        end
                        if choiceAllowed and not seenIDs[choice.id] then
                            seenIDs[choice.id] = true
                            local item = Util.clone(choice)
                            item.sourceProviderID = provider.id
                            item.sourceKind = item.sourceKind or provider.sourceKind
                            item.order = tonumber(item.order) or tonumber(provider.order) or 50
                            choices[#choices + 1] = item
                        end
                    end
                end
            end
        end
    end

    if #choices > 1 then PC_Util.sort(choices, compareByOrderThenId) end
    return choices
end

function PackRegistry.RegisterDialogueBlock(blockSpec)
    if type(blockSpec) ~= "table" then return nil, "block_spec_required" end
    local id = blockSpec.id
    if type(id) ~= "string" or id == "" then return nil, "block_id_required" end
    local pack = blockSpec.packID and PackRegistry.Packs[blockSpec.packID]
    local reqCaps = blockSpec.capabilitiesRequired
    if (not reqCaps or #reqCaps == 0) and pack and pack.capabilitiesRequired then
        reqCaps = pack.capabilitiesRequired
    end

    local block = {
        id = id,
        category = tostring(blockSpec.category or "general"),
        ownerModID = blockSpec.ownerModID or "core",
        priority = tonumber(blockSpec.priority) or 100,
        weight = tonumber(blockSpec.weight) or 100,
        gates = Util.clone(blockSpec.gates or {}),
        entryNode = blockSpec.entryNode or "opening",
        nodes = Util.clone(blockSpec.nodes or {}),
        metadata = Util.clone(blockSpec.metadata or {}),
        capabilitiesRequired = Util.clone(reqCaps or {}),
        packID = blockSpec.packID,
    }
    PackRegistry.DialogueBlocks[id] = block
    bumpRevision()
    return Util.clone(block)
end

function PackRegistry.UnregisterDialogueBlock(blockID)
    if not PackRegistry.DialogueBlocks[blockID] then return false, "block_not_found" end
    PackRegistry.DialogueBlocks[blockID] = nil
    bumpRevision()
    return true
end

function PackRegistry.PeekDialogueBlock(blockID)
    return PackRegistry.DialogueBlocks[blockID]
end

function PackRegistry.GetDialogueBlock(blockID)
    local block = PackRegistry.DialogueBlocks[blockID]
    return block and Util.clone(block) or nil
end

function PackRegistry.PeekDialogueBlocks(category)
    if not _cachedBlocks or _cachedBlocksRev ~= PackRegistry.Revision then
        local all = {}
        for _, block in pairs(PackRegistry.DialogueBlocks) do
            all[#all + 1] = block
        end
        if #all > 1 then PC_Util.sort(all, compareByPriorityDescThenId) end
        _cachedBlocks = all
        _cachedBlocksRev = PackRegistry.Revision
    end
    if category == nil then return _cachedBlocks end
    local filtered = {}
    for i = 1, #_cachedBlocks do
        if _cachedBlocks[i].category == category then
            filtered[#filtered + 1] = _cachedBlocks[i]
        end
    end
    return filtered
end

function PackRegistry.ListDialogueBlocks(category)
    local peeked = PackRegistry.PeekDialogueBlocks(category)
    local output = {}
    for i = 1, #peeked do output[i] = Util.clone(peeked[i]) end
    return output
end

function PackRegistry.SelectDialogueBlock(category, context, seed)
    local blocks = PackRegistry.PeekDialogueBlocks(category)
    local eligible = {}
    local capabilities = context and (context.capabilities or (context.actor and context.actor.capabilities))
    for i = 1, #blocks do
        local block = blocks[i]
        local capsAllowed = true
        if block.capabilitiesRequired and #block.capabilitiesRequired > 0 then
            if capabilities ~= nil then
                for j = 1, #block.capabilitiesRequired do
                    if not hasCapability(capabilities, block.capabilitiesRequired[j]) then
                        capsAllowed = false
                        break
                    end
                end
            elseif context and context.strictCapabilities == true then
                capsAllowed = false
            end
        end
        if capsAllowed and Flow.EvaluateGates(block.gates, context) then
            eligible[#eligible + 1] = block
        end
    end
    if #eligible == 0 then return nil, "no_eligible_blocks" end
    if #eligible == 1 then return Util.clone(eligible[1]) end

    local topPriority = eligible[1].priority
    local tier = {}
    local totalWeight = 0
    for i = 1, #eligible do
        if eligible[i].priority == topPriority then
            tier[#tier + 1] = eligible[i]
            totalWeight = totalWeight + math.max(1, tonumber(eligible[i].weight) or 100)
        end
    end
    if #tier == 1 then return Util.clone(tier[1]) end

    local hash = Util.hash(tostring(seed or "flow_block") .. ":" .. tostring(category or ""))
    local roll = (hash % totalWeight) + 1
    local current = 0
    for i = 1, #tier do
        current = current + math.max(1, tonumber(tier[i].weight) or 100)
        if roll <= current then return Util.clone(tier[i]) end
    end
    return Util.clone(tier[#tier])
end

PacksSlice.attach(PackRegistry, bumpRevision)

return PackRegistry
