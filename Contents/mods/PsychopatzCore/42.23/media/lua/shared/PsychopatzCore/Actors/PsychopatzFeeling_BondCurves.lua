-- Bond-modulated PAD impulse multipliers, decay half-life scaling, and cutoff rules (E6).
-- Internal cohesive slice owned by PsychopatzCore.Feeling (0 save bytes, 0 OnTick).
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero hot-path closures).

local KinRoles = require "PsychopatzCore/ConvoEngine/EpistemicReference_KinRoles"

local BondCurves = {}

-- Distinct PAD physics & escalation boundaries per bond profile:
--   parent_to_child : deep hurt + parental authority (+D), NEVER Strike-1 weapon_warning; estranges only on sustained severe abuse (3+ strikes)
--   child_to_parent : disbelief + hurt (-D), no Strike-1 weapon_warning, estranges on 3+ strikes
--   spouse_lover    : deep personal sting, no Strike-1 weapon_warning, strong apology healing
--   sibling_friend  : faster sharp pushback + faster cooling (0.65x grudge half-life)
--   estranged_ex    : bitter confirmation (1.35x hit), slow cooling (1.45x), rapid cutoff (1 strike)
--   companion_role  : team morale sting, moderate cutoff (2 strikes)
--   trader          : commercial boundary + caravan blacklist warning, 2-strike cutoff
--   stranger        : standard rapid cutoff, weapon_warning allowed for aggressive/brave
local PROFILES = {
    parent_to_child = {
        negVMult = 1.15, negAMult = 0.90, negDAdd = 16, minDOnInsult = 14,
        apologyVMult = 1.25, apologyAMult = 1.20, decayHalfLifeMult = 0.90,
        strikeCutoffMin = 3, suppressWeaponWarningStrike1 = true,
        strike1Hint = "sad",
    },
    child_to_parent = {
        negVMult = 1.20, negAMult = 0.95, negDAdd = -10, minDOnInsult = nil,
        apologyVMult = 1.20, apologyAMult = 1.15, decayHalfLifeMult = 0.95,
        strikeCutoffMin = 3, suppressWeaponWarningStrike1 = true,
        strike1Hint = "sad",
    },
    spouse_lover = {
        negVMult = 1.30, negAMult = 1.10, negDAdd = -4, minDOnInsult = nil,
        apologyVMult = 1.25, apologyAMult = 1.20, decayHalfLifeMult = 1.05,
        strikeCutoffMin = 2, suppressWeaponWarningStrike1 = true,
        strike1Hint = "sad",
    },
    sibling_friend = {
        negVMult = 1.05, negAMult = 1.20, negDAdd = 8, minDOnInsult = nil,
        apologyVMult = 1.20, apologyAMult = 1.25, decayHalfLifeMult = 0.65,
        strikeCutoffMin = 2, suppressWeaponWarningStrike1 = true,
        strike1Hint = nil,
    },
    estranged_ex = {
        negVMult = 1.35, negAMult = 1.15, negDAdd = 10, minDOnInsult = nil,
        apologyVMult = 0.65, apologyAMult = 0.75, decayHalfLifeMult = 1.45,
        strikeCutoffMin = 1, suppressWeaponWarningStrike1 = false,
        strike1Hint = "disgust",
    },
    companion_role = {
        negVMult = 1.10, negAMult = 1.05, negDAdd = 6, minDOnInsult = nil,
        apologyVMult = 1.15, apologyAMult = 1.10, decayHalfLifeMult = 0.85,
        strikeCutoffMin = 2, suppressWeaponWarningStrike1 = false,
        strike1Hint = nil,
    },
    trader = {
        negVMult = 1.05, negAMult = 1.10, negDAdd = 8, minDOnInsult = nil,
        apologyVMult = 0.95, apologyAMult = 1.00, decayHalfLifeMult = 1.10,
        strikeCutoffMin = 2, suppressWeaponWarningStrike1 = false,
        strike1Hint = nil,
    },
    stranger = {
        negVMult = 1.00, negAMult = 1.00, negDAdd = 0, minDOnInsult = nil,
        apologyVMult = 1.00, apologyAMult = 1.00, decayHalfLifeMult = 1.00,
        strikeCutoffMin = 2, suppressWeaponWarningStrike1 = false,
        strike1Hint = nil,
    },
}

function BondCurves.ResolveProfile(ctx, rel, bond, actor)
    if type(ctx) == "table" and type(ctx.bondProfile) == "string" and PROFILES[ctx.bondProfile] then
        return ctx.bondProfile, PROFILES[ctx.bondProfile]
    end
    local id = KinRoles.ResolveBondProfile(ctx, rel, bond, actor)
    return id, PROFILES[id] or PROFILES.stranger
end

function BondCurves.GetRule(profileID)
    return PROFILES[tostring(profileID or "stranger")] or PROFILES.stranger
end

local OFFENSE_ACTS = {
    INSULT = true, HOSTILE_REMARK = true, MOCK = true,
    VILE_HARASSMENT = true, HATE_SPEECH = true, THREATEN = true,
}

-- Modulates raw (dV, dA, dD, hint) by bond profile.
function BondCurves.ModulateImpulse(actID, dV, dA, dD, hint, rel, opts)
    opts = type(opts) == "table" and opts or {}
    local profileID, rule = BondCurves.ResolveProfile(opts, rel, opts.bond, opts.actor or opts.speakerActor)
    if profileID == "stranger" then return dV, dA, dD, hint, profileID end

    local strikes = math.max(1, tonumber(opts.offenseCount) or tonumber(opts.hostilityCount) or 1)
    if OFFENSE_ACTS[actID] then
        dV = dV * rule.negVMult
        dA = dA * rule.negAMult
        dD = dD + rule.negDAdd
        if rule.minDOnInsult ~= nil and dD < rule.minDOnInsult then
            dD = rule.minDOnInsult
        end
        if strikes == 1 and actID ~= "HATE_SPEECH" and rule.strike1Hint then
            if profileID == "parent_to_child" and actID ~= "VILE_HARASSMENT" then
                hint = rule.strike1Hint
            elseif profileID ~= "parent_to_child" and hint == nil then
                hint = rule.strike1Hint
            end
        end
    elseif actID == "APOLOGIZE" and dV > 0 then
        dV = dV * rule.apologyVMult
        dA = dA * rule.apologyAMult
    end
    return dV, dA, dD, hint, profileID
end

function BondCurves.DecayMultiplier(ctx, rel, bond, actor)
    local _, rule = BondCurves.ResolveProfile(ctx, rel, bond, actor)
    return rule.decayHalfLifeMult or 1.0
end

-- Enforces bond-specific cutoff thresholds (e.g. Parent->Child never weapon_warning on Strike 1).
function BondCurves.FilterEscalation(profileID, actID, strikes, hostileCutoff, escalationAction, escalationExit)
    local rule = BondCurves.GetRule(profileID)
    strikes = math.max(1, tonumber(strikes) or 1)
    if actID == "HATE_SPEECH" then
        -- Hard safety invariant: hate_speech always cuts off!
        return hostileCutoff, escalationAction, escalationExit
    end
    if rule.suppressWeaponWarningStrike1 and strikes < (rule.strikeCutoffMin or 2) then
        if escalationAction == "weapon_warning" then
            escalationAction = nil
        end
        if profileID == "parent_to_child" or profileID == "child_to_parent" then
            hostileCutoff = false
            escalationAction = nil
            escalationExit = nil
        end
    end
    return hostileCutoff, escalationAction, escalationExit
end

return BondCurves
