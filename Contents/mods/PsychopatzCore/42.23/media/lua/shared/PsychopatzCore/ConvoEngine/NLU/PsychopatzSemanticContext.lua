local PC_Util = require "PsychopatzCore/Collections/PC_Util"

local function compareByPriorityDescThenId(left, right)
    if left.priority ~= right.priority then
        return (left.priority or 0) > (right.priority or 0)
    end
    return tostring(left.id) < tostring(right.id)
end
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Semantics = PsychopatzCore.ConvoEngine.NLU
local IR = Semantics.IR
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticIR"
local Context = Semantics.Context or {}
Semantics.Context = Context

Context.Resolvers = Context.Resolvers or {}

function Context.RegisterResolver(id, resolver, priority)
    if type(id) ~= "string" or id == "" or type(resolver) ~= "function" then
        return false, "invalid_context_resolver"
    end
    Context.Resolvers[id] = {
        id = id,
        resolve = resolver,
        priority = tonumber(priority) or 0,
    }
    return true, Context.Resolvers[id]
end

local function orderedResolvers()
    local output = {}
    local id
    local resolver
    for id, resolver in pairs(Context.Resolvers) do
        output[#output + 1] = resolver
    end
    PC_Util.sort(output, compareByPriorityDescThenId)
    return output
end

function Context.Resolve(ir, context, options)
    local valid, validationReason = IR.Validate(ir)
    if valid ~= true then
        return nil, validationReason or "invalid_ir"
    end
    options = type(options) == "table" and options or {}
    local output = IR.Clone(ir)
    local failures = {}

    local resolvers = orderedResolvers()
    for _, resolver in ipairs(resolvers) do
        local ok
        local resolved
        ok, resolved = pcall(resolver.resolve, output, context, options)
        local resolvedValid
        if ok and type(resolved) == "table" then
            resolvedValid = IR.Validate(resolved)
        end
        if ok and type(resolved) == "table" and resolvedValid == true then
            output = resolved
        elseif not ok then
            failures[#failures + 1] = resolver.id
        end
    end

    local diagnostics = output.diagnostics or {}
    diagnostics.contextResolvers = #resolvers
    diagnostics.contextResolverFailures = failures
    output.diagnostics = diagnostics
    return output
end

function Context.ClearResolvers()
    Context.Resolvers = {}
end

return Context
