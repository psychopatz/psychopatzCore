-- ConvoEngine: hand-written
-- Generic, reusable semantic dialogue flow, gate evaluator, and emergent
-- utility-weighted outcome selector for PsychopatzCore.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero hot-path closures).

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Flow = PsychopatzCore.ConvoEngine.DialogueFlow or {}
PsychopatzCore.ConvoEngine.DialogueFlow = Flow

local Util = require "PsychopatzCore/Actors/PsychopatzActorUtil"

local function compare(actual, op, expected)
    op = op or "=="
    if op == "==" then return tostring(actual or "") == tostring(expected or "")
    elseif op == "~=" or op == "!=" then return tostring(actual or "") ~= tostring(expected or "") end
    local numActual = tonumber(actual)
    local numExpected = tonumber(expected)
    if numActual == nil or numExpected == nil then return false end
    if op == ">=" then return numActual >= numExpected
    elseif op == "<=" then return numActual <= numExpected
    elseif op == ">" then return numActual > numExpected
    elseif op == "<" then return numActual < numExpected end
    return false
end

local function getNestedField(root, path)
    if type(root) ~= "table" or type(path) ~= "string" then return nil end
    local current = root
    for token in string.gmatch(path, "[^%.]+") do
        if type(current) ~= "table" then return nil end
        current = current[token]
    end
    return current
end

function Flow.Compare(actual, op, expected) return compare(actual, op, expected) end
function Flow.GetField(root, path) return getNestedField(root, path) end

function Flow.EvaluateGate(gate, context)
    if type(gate) ~= "table" then return true end
    context = type(context) == "table" and context or {}
    if gate.capabilityRequired then
        local caps = context.capabilities
        if type(caps) ~= "table" or caps[gate.capabilityRequired] ~= true then
            return false, "capability_missing"
        end
    end
    local path = gate.field or gate.path or gate.key
    if path then
        local actual = getNestedField(context, path)
        if actual == nil and type(context.actor) == "table" then
            actual = getNestedField(context.actor, path)
        end
        if actual == nil and type(context.actor) == "table" and context.actor.relationship then
            actual = getNestedField(context.actor.relationship, path)
        end
        local expected = gate.value ~= nil and gate.value or gate.expected
        local op = gate.operator or gate.op or "=="
        if not compare(actual, op, expected) then
            return false, gate.failReason or "condition_mismatch"
        end
    end
    return true
end

function Flow.EvaluateGates(gates, context)
    if type(gates) ~= "table" then return true end
    for index = 1, #gates do
        local ok, reason = Flow.EvaluateGate(gates[index], context)
        if not ok then return false, reason end
    end
    return true
end

function Flow.FilterChoices(choices, context)
    if type(choices) ~= "table" then return {} end
    context = type(context) == "table" and context or {}
    local caps = context.capabilities
    local output = {}
    for index = 1, #choices do
        local choice = choices[index]
        if type(choice) == "table" then
            local allowed = true
            if choice.capabilityRequired and caps ~= nil and caps[choice.capabilityRequired] ~= true then
                allowed = false
            end
            if allowed and choice.gates then
                allowed = Flow.EvaluateGates(choice.gates, context)
            end
            if allowed then output[#output + 1] = Util.clone(choice) end
        end
    end
    return output
end

function Flow.ResolveOutcome(choice, context, seed)
    if type(choice) ~= "table" then return nil end
    local outcomes = choice.outcomes
    if type(outcomes) ~= "table" or #outcomes == 0 then
        return {
            id = "default", text = choice.text, textKey = choice.textKey,
            responseKey = choice.responseKey, next = choice.next or "$root",
        }
    end
    local eligible, totalWeight = {}, 0
    for index = 1, #outcomes do
        local outcome = outcomes[index]
        if type(outcome) == "table" and (not outcome.gates or Flow.EvaluateGates(outcome.gates, context)) then
            local weight = math.max(1, tonumber(outcome.weight) or 100)
            eligible[#eligible + 1] = { outcome = outcome, weight = weight }
            totalWeight = totalWeight + weight
        end
    end
    if #eligible == 0 then return outcomes[1] end
    if #eligible == 1 then return eligible[1].outcome end
    local hash = Util.hash(tostring(seed or "flow_seed") .. ":" .. tostring(choice.id or ""))
    local roll = (hash % totalWeight) + 1
    local current = 0
    for index = 1, #eligible do
        current = current + eligible[index].weight
        if roll <= current then return eligible[index].outcome end
    end
    return eligible[#eligible].outcome
end

local function extractUtilityInputs(ctx)
    ctx = type(ctx) == "table" and ctx or {}
    local axes = type(ctx.axes) == "table" and ctx.axes or nil
    if not axes then
        local pers = PsychopatzCore and PsychopatzCore.ActorPersonality or nil
        if pers and type(pers.Resolve) == "function" and (ctx.actor or ctx.personality) then
            local prof = pers.Resolve(ctx.actor or { personality = ctx.personality, role = ctx.role, traits = ctx.traits })
            axes = type(prof) == "table" and prof.axes or {}
        else
            axes = type(ctx.personality) == "table" and ctx.personality or {}
        end
    end
    local pad = type(ctx.pad) == "table" and ctx.pad or {}
    local rel = type(ctx.relationship) == "table" and ctx.relationship or {}
    local bond = type(ctx.bond) == "table" and ctx.bond or (type(rel.bond) == "table" and rel.bond or {})
    local gist = type(ctx.gist) == "table" and ctx.gist or nil
    local role = tostring(ctx.role or ctx.roleID or ctx.actorRole
        or (type(ctx.actor) == "table" and (ctx.actor.role or ctx.actor.archetypeID)) or "neutral")
    local pat = string.lower(tostring(ctx.patienceLevel or ""))
    return {
        axes = axes,
        v = tonumber(ctx.padV ~= nil and ctx.padV or pad.v) or 0,
        a = tonumber(ctx.padA ~= nil and ctx.padA or pad.a) or 18,
        d = tonumber(ctx.padD ~= nil and ctx.padD or pad.d) or 0,
        approval = tonumber(ctx.approval ~= nil and ctx.approval or rel.approval) or 0,
        respect = tonumber(ctx.respect ~= nil and ctx.respect or rel.respect) or 0,
        familiarity = tonumber(ctx.familiarity ~= nil and ctx.familiarity or rel.familiarity) or 0,
        bondClass = string.lower(tostring(ctx.bondClass or bond.bondClass or bond.class or "")),
        isEstranged = (ctx.isEstranged == true) or (bond.isEstranged == true) or (bond.estranged == true),
        role = role,
        gist = gist,
        injured = (ctx.injured == true or ctx.speakerInjured == true),
        hungry = (ctx.hungry == true or ctx.thirsty == true),
        busy = (ctx.busy == true or ctx.inCombat == true),
        exhausted = (pat == "exhausted" or pat == "low" or ctx.tired == true),
        activity = string.lower(tostring(ctx.activity or "")),
        interruptedActivity = string.lower(tostring(ctx.interruptedActivity or "")),
    }
end

-- Emergent utility-weighted outcome selector (E5):
-- Score = BaseWeight + sum(Axis_0_100 * w) + PAD(V,A,D) + Standing/Bond
--       + VoiceProfileRegistry.GetChoiceBias(role, strategy) + Gist + LiveUrgency.
-- Hard safety gates (`hardLock = true` or `gates`) stay strictly non-probabilistic.
function Flow.ResolveUtilityOutcome(outcomes, ctx, seed)
    if type(outcomes) ~= "table" or #outcomes == 0 then return nil, { reason = "no_outcomes" } end
    ctx = type(ctx) == "table" and ctx or {}
    local inp = extractUtilityInputs(ctx)
    local vpr = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.VoiceProfileRegistry or nil

    local scored = {}
    local scoresMap = {}
    local bestRaw, bestRawItem = nil, nil

    for i = 1, #outcomes do
        local o = outcomes[i]
        if type(o) == "table" and (not o.gates or Flow.EvaluateGates(o.gates, ctx)) then
            local oid = tostring(o.id or i)
            if o.hardLock == true then
                scoresMap[oid] = 1000
                return o, { chosenID = oid, chosenScore = 1000, hardLocked = true, scores = scoresMap }
            end
            local s = tonumber(o.baseWeight) or tonumber(o.weight) or 0
            if type(o.axes) == "table" then
                for k, w in pairs(o.axes) do
                    local av = tonumber(inp.axes[k]) or 50
                    s = s + (av * (tonumber(w) or 0))
                end
            end
            if type(o.pad) == "table" then
                s = s + (inp.v * (tonumber(o.pad.v) or 0))
                    + (inp.a * (tonumber(o.pad.a) or 0))
                    + (inp.d * (tonumber(o.pad.d) or 0))
            end
            if type(o.standing) == "table" then
                s = s + (inp.approval * (tonumber(o.standing.approval) or 0))
                    + (inp.respect * (tonumber(o.standing.respect) or 0))
                    + (inp.familiarity * (tonumber(o.standing.familiarity) or 0))
            end
            if type(o.bond) == "table" then
                if inp.isEstranged and o.bond.estranged ~= nil then
                    s = s + (tonumber(o.bond.estranged) or 0)
                elseif inp.bondClass ~= "" and o.bond[inp.bondClass] ~= nil then
                    s = s + (tonumber(o.bond[inp.bondClass]) or 0)
                end
            end
            if type(o.strategy) == "string" and o.strategy ~= "" and vpr and type(vpr.GetChoiceBias) == "function" then
                local bias = tonumber(vpr.GetChoiceBias(inp.role, o.strategy)) or 0
                s = s + (bias * (tonumber(o.strategyScale) or 80))
            end
            if type(o.gist) == "table" and type(inp.gist) == "table" then
                s = s + ((tonumber(inp.gist.tension) or 0) * (tonumber(o.gist.tension) or 0))
                    + ((tonumber(inp.gist.offenseCount) or 0) * (tonumber(o.gist.offenseCount) or 0))
                if inp.gist.gaveSpace == true and o.gist.gaveSpace ~= nil then
                    s = s + (tonumber(o.gist.gaveSpace) or 0)
                end
            end
            if type(o.urgency) == "table" then
                if inp.injured and o.urgency.injured ~= nil then s = s + (tonumber(o.urgency.injured) or 0) end
                if inp.hungry and o.urgency.hungry ~= nil then s = s + (tonumber(o.urgency.hungry) or 0) end
                if inp.busy and o.urgency.busy ~= nil then s = s + (tonumber(o.urgency.busy) or 0) end
                if inp.exhausted and o.urgency.exhausted ~= nil then s = s + (tonumber(o.urgency.exhausted) or 0) end
            end
            if type(o.activity) == "table" and inp.activity ~= "" and o.activity[inp.activity] ~= nil then
                s = s + (tonumber(o.activity[inp.activity]) or 0)
            end
            if type(o.interruptedActivity) == "table" and inp.interruptedActivity ~= ""
                and o.interruptedActivity[inp.interruptedActivity] ~= nil
            then
                s = s + (tonumber(o.interruptedActivity[inp.interruptedActivity]) or 0)
            end
            if tonumber(o.bonus) ~= nil then s = s + tonumber(o.bonus) end

            local rounded = math.floor(s * 10 + 0.5) / 10
            scoresMap[oid] = rounded
            if bestRaw == nil or rounded > bestRaw then
                bestRaw, bestRawItem = rounded, o
            end
            local minScore = tonumber(o.minScore) or 0
            local weight = (rounded > minScore) and math.max(1, math.floor(rounded + 0.5)) or 0
            if weight > 0 then
                scored[#scored + 1] = { outcome = o, id = oid, score = rounded, weight = weight }
            end
        end
    end

    if #scored == 0 then
        if not bestRawItem then return nil, { reason = "all_gated", scores = scoresMap } end
        return bestRawItem, {
            chosenID = tostring(bestRawItem.id or 1), chosenScore = bestRaw,
            totalWeight = 0, scores = scoresMap,
        }
    end
    if #scored == 1 or seed == nil or ctx.deterministicMax == true then
        local pick = scored[1]
        for i = 2, #scored do
            if scored[i].score > pick.score then pick = scored[i] end
        end
        return pick.outcome, {
            chosenID = pick.id, chosenScore = pick.score,
            totalWeight = pick.weight, scores = scoresMap,
        }
    end

    local totalWeight = 0
    for i = 1, #scored do totalWeight = totalWeight + scored[i].weight end
    local roll = (Util.hash(tostring(seed) .. ":util") % totalWeight) + 1
    local cursor = 0
    for i = 1, #scored do
        cursor = cursor + scored[i].weight
        if roll <= cursor then
            return scored[i].outcome, {
                chosenID = scored[i].id, chosenScore = scored[i].score,
                totalWeight = totalWeight, roll = roll, scores = scoresMap,
            }
        end
    end
    local last = scored[#scored]
    return last.outcome, { chosenID = last.id, chosenScore = last.score, totalWeight = totalWeight, scores = scoresMap }
end

local GameplayOutcomes = require "PsychopatzCore/ConvoEngine/DialogueFlow_GameplayOutcomes"
GameplayOutcomes.Attach(Flow)

return Flow
