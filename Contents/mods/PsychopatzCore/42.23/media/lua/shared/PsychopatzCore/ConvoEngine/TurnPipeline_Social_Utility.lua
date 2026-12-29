-- Emergent utility-weighted conflict & de-escalation outcome resolvers for TurnPipeline_Social.
-- Uses PsychopatzCore.ConvoEngine.DialogueFlow.ResolveUtilityOutcome (E5).
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero hot-path closures).

local BondCurves = require "PsychopatzCore/Actors/PsychopatzFeeling_BondCurves"

local Utility = {}

local _flowMod = nil
local function getFlow()
    if _flowMod ~= nil then return _flowMod or nil end
    local f = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.DialogueFlow or nil
    if not (type(f) == "table" and type(f.ResolveUtilityOutcome) == "function") then
        local ok, mod = pcall(require, "PsychopatzCore/ConvoEngine/DialogueFlow")
        f = (ok and type(mod) == "table") and mod or false
    end
    _flowMod = f
    return f or nil
end

local THREAT_OUTCOMES = {
    {
        id = "weapon_warning",
        baseWeight = -50,
        axes = { aggression = 0.90, bravery = 0.70 },
        pad = { a = 0.25, d = 0.35 },
        strategy = "CHALLENGE",
        strategyScale = 60,
    },
    {
        id = "defy",
        baseWeight = -22,
        axes = { bravery = 0.95, loyalty = 0.20, aggression = 0.15 },
        pad = { d = 0.35 },
        strategy = "DEFEND",
        strategyScale = 60,
    },
    {
        id = "comply",
        baseWeight = 62,
        axes = { bravery = -0.95, aggression = -0.50 },
        pad = { d = -0.45 },
        urgency = { injured = 22 },
        strategy = "WITHDRAW",
        strategyScale = 50,
    },
}

local DEESCALATE_OUTCOMES = {
    {
        id = "deep_cool",
        dA = -30,
        tensionDrop = 20,
        dV = 8,
        baseWeight = -25,
        axes = { forgiveness = 0.85, compassion = 0.30, aggression = -0.40 },
        pad = { v = 0.25, a = -0.15 },
        bond = { family = 24, lover = 24, friend = 14, estranged = -30, enmity = -35 },
        strategy = "DEESCALATE",
        strategyScale = 50,
    },
    {
        id = "standard_cool",
        dA = -25,
        tensionDrop = 15,
        dV = 4,
        baseWeight = 32,
        axes = { forgiveness = 0.20 },
    },
    {
        id = "guarded_cool",
        dA = -25,
        tensionDrop = 15,
        dV = 0,
        baseWeight = 18,
        axes = { aggression = 0.55, forgiveness = -0.45 },
        pad = { v = -0.25, a = 0.20 },
        strategy = "CHALLENGE",
        strategyScale = 45,
    },
}

function Utility.ResolveThreatResponse(actor, axes, pad, rel, gist, opts)
    opts = type(opts) == "table" and opts or {}
    local flow = getFlow()
    local role = opts.role or (type(actor) == "table" and (actor.role or actor.archetypeID)) or "neutral"
    if flow and type(flow.ResolveUtilityOutcome) == "function" then
        local picked, diag = flow.ResolveUtilityOutcome(THREAT_OUTCOMES, {
            actor = actor,
            axes = axes,
            pad = pad,
            relationship = rel,
            gist = gist,
            role = role,
            injured = opts.injured == true,
            deterministicMax = (opts.seed == nil),
        }, opts.seed)
        if type(picked) == "table" then
            return picked.id, diag
        end
    end
    local agg = tonumber(axes and axes.aggression) or 50
    local bra = tonumber(axes and axes.bravery) or 50
    if agg >= 65 and bra >= 55 then return "weapon_warning", nil end
    if bra <= 35 then return "comply", nil end
    return "defy", nil
end

function Utility.ResolveDeescalateCooling(actor, axes, pad, rel, gist, opts)
    opts = type(opts) == "table" and opts or {}
    local flow = getFlow()
    local role = opts.role or (type(actor) == "table" and (actor.role or actor.archetypeID)) or "neutral"
    if flow and type(flow.ResolveUtilityOutcome) == "function" then
        local picked, diag = flow.ResolveUtilityOutcome(DEESCALATE_OUTCOMES, {
            actor = actor,
            axes = axes,
            pad = pad,
            relationship = rel,
            gist = gist,
            role = role,
            deterministicMax = (opts.seed == nil),
        }, opts.seed)
        if type(picked) == "table" then
            return {
                id = picked.id,
                dA = tonumber(picked.dA) or -25,
                tensionDrop = tonumber(picked.tensionDrop) or 15,
                dV = tonumber(picked.dV) or 0,
                diag = diag,
            }
        end
    end
    return { id = "standard_cool", dA = -25, tensionDrop = 15, dV = 4 }
end

function Utility.ResolveEscalation(actID, isRadio, hostileCutoff, actor, axes, pad, rel, gist, opts)
    opts = type(opts) == "table" and opts or {}
    local escalationAction, escalationExit, threatOutcome = nil, nil, nil
    local bondProfile = BondCurves.ResolveProfile(opts, rel, rel and rel.bond or opts.bond, actor)
    local strikes = math.max(1, tonumber(gist and gist.offenseCount) or tonumber(rel and rel.hostilityCount) or 1)
    if actID == "THREATEN" and not isRadio then
        threatOutcome = Utility.ResolveThreatResponse(actor, axes, pad, rel, gist, opts)
    end
    if hostileCutoff and (actID == "VILE_HARASSMENT" or actID == "HATE_SPEECH"
        or actID == "THREATEN" or actID == "INSULT" or actID == "HOSTILE_REMARK")
    then
        if isRadio then
            escalationExit = "radio_cutoff"
        else
            local agg = tonumber(axes and axes.aggression) or 50
            local bra = tonumber(axes and axes.bravery) or 50
            if actID == "THREATEN" and threatOutcome then
                if threatOutcome == "weapon_warning" then escalationAction = "weapon_warning"
                elseif threatOutcome == "comply" then escalationAction = "step_back"
                else escalationAction = (agg >= 65 and bra >= 55) and "weapon_warning" or "walk_away" end
            elseif agg >= 65 and bra >= 55 then
                escalationAction = "weapon_warning"
            elseif bra <= 35 then
                escalationAction = "step_back"
            else
                escalationAction = "walk_away"
            end
            escalationExit = "hostile_cutoff"
        end
    end
    local filteredCutoff, filteredAction, filteredExit = BondCurves.FilterEscalation(
        bondProfile, actID, strikes, hostileCutoff, escalationAction, escalationExit
    )
    return filteredAction, filteredExit, threatOutcome, filteredCutoff, bondProfile
end

return Utility
