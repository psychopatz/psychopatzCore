-- Emergent Utility Outcomes for 5 core gameplay acts (E6):
--   1. RECRUIT         (JOIN_NOW | ASK_FOR_SUPPLIES_OR_FAVOR | HESITATE_NEED_TRUST | FLAT_REFUSE)
--   2. HAGGLE          (ACCEPT_DISCOUNT | COUNTER_OFFER | HOLD_FIRM | GET_ANNOYED)
--   3. TACTICAL_ASSESS (PUSH_ATTACK | HOLD_CHOKE | FALL_BACK | PANIC_BOLT)
--   4. SHARE / FAVOR   (SHARE_FREELY | ASK_FOR_SWAP | HESITATE_LOW_STOCK | REFUSE_SELFISH)
--   5. DISCLOSURE      (TELL_TRUTH | PARTIAL_HINT | EVADE_DEFLECT)
-- Powered strictly by DialogueFlow.ResolveUtilityOutcome (0 save bytes, 0 split systems).
-- Hard safety locks (IsTradeLockedOut, hostile/unforgivable gates) stay strictly non-probabilistic.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero hot-path closures).

local GameplayOutcomes = {}

local _disclosureMod = nil
local function getDisclosure()
    if _disclosureMod ~= nil then return _disclosureMod or nil end
    local mod = PsychopatzCore and PsychopatzCore.DisclosureTraits or nil
    if not mod then
        local ok, loaded = pcall(require, "PsychopatzCore/Actors/PsychopatzDisclosureTraits")
        mod = (ok and type(loaded) == "table") and loaded or false
    end
    _disclosureMod = mod
    return mod or nil
end

local function resolveAxes(ctx)
    if type(ctx.axes) == "table" then return ctx.axes end
    local pers = PsychopatzCore and PsychopatzCore.ActorPersonality or nil
    if pers and type(pers.Resolve) == "function" and (ctx.actor or ctx.personality) then
        local prof = pers.Resolve(ctx.actor or { personality = ctx.personality, role = ctx.role, traits = ctx.traits })
        if type(prof) == "table" and type(prof.axes) == "table" then return prof.axes end
    end
    return type(ctx.personality) == "table" and ctx.personality or {}
end

local function makeContextCopy(ctx, axes)
    local out = {}
    if type(ctx) == "table" then
        for k, v in pairs(ctx) do out[k] = v end
    end
    out.axes = axes
    return out
end

function GameplayOutcomes.Attach(Flow)
    -- 1. RECRUIT: JOIN_NOW | ASK_FOR_SUPPLIES_OR_FAVOR | HESITATE_NEED_TRUST | FLAT_REFUSE
    function Flow.ResolveRecruitOutcome(ctx, seed)
        ctx = type(ctx) == "table" and ctx or {}
        local axes = resolveAxes(ctx)
        local rel = type(ctx.relationship) == "table" and ctx.relationship or {}
        local app = tonumber(ctx.approval ~= nil and ctx.approval or rel.approval) or 0
        local bra = tonumber(axes.bravery) or 50
        local mat = tonumber(axes.materialism) or 50
        local threatCount = tonumber(ctx.threatCount or ctx.nearbyZombies) or 0
        local activeThreat = (ctx.activeThreat == true) or (threatCount >= 3)
        local safetyBoost = (activeThreat and bra <= 40) and 48 or (activeThreat and 12 or 0)
        local hardRefuse = (ctx.isHostile == true) or (ctx.hostile == true) or (ctx.unforgivable == true) or (app <= -35)

        local outcomes = {
            {
                id = "FLAT_REFUSE",
                hardLock = hardRefuse,
                baseWeight = 18,
                axes = { aggression = 0.55, sociability = -0.50, loyalty = 0.30 },
                pad = { v = -0.75 },
                standing = { approval = -0.85, respect = -0.35 },
                bond = { estranged = 55, enmity = 75, family = -40, lover = -45, friend = -30 },
                urgency = { busy = 15, exhausted = 18 },
                strategy = "WITHDRAW", strategyScale = 50,
            },
            {
                id = "JOIN_NOW",
                baseWeight = -10,
                bonus = safetyBoost,
                axes = { sociability = 0.55, compassion = 0.45, materialism = -0.45, bravery = -0.15 },
                pad = { v = 0.55 },
                standing = { approval = 0.85, respect = 0.50, familiarity = 0.30 },
                bond = { family = 45, lover = 50, friend = 35, estranged = -50, enmity = -60 },
                urgency = { injured = 16, hungry = 12 },
                strategy = "VOLUNTEER", strategyScale = 60,
            },
            {
                id = "ASK_FOR_SUPPLIES_OR_FAVOR",
                baseWeight = -22,
                bonus = (mat >= 65) and 24 or 0,
                axes = { materialism = 1.15, compassion = -0.25, sociability = 0.15 },
                pad = { v = 0.15 },
                standing = { approval = 0.25, respect = 0.20 },
                urgency = { hungry = 26, injured = 14 },
                strategy = "NEGOTIATE", strategyScale = 70,
            },
            {
                id = "HESITATE_NEED_TRUST",
                baseWeight = 22,
                axes = { loyalty = 0.45, sociability = -0.25, bravery = 0.10 },
                pad = { v = -0.10 },
                standing = { approval = 0.15, familiarity = -0.45 },
                urgency = { busy = 12 },
                strategy = "EXPRESS_UNCERTAINTY", strategyScale = 55,
            },
        }
        return Flow.ResolveUtilityOutcome(outcomes, makeContextCopy(ctx, axes), seed)
    end

    -- 2. HAGGLE: ACCEPT_DISCOUNT | COUNTER_OFFER | HOLD_FIRM | GET_ANNOYED
    -- Hard non-probabilistic lock when trade/session is locked out!
    function Flow.ResolveHaggleOutcome(ctx, seed)
        ctx = type(ctx) == "table" and ctx or {}
        local axes = resolveAxes(ctx)
        local rel = type(ctx.relationship) == "table" and ctx.relationship or {}
        local app = tonumber(ctx.approval ~= nil and ctx.approval or rel.approval) or 0
        local pad = type(ctx.pad) == "table" and ctx.pad or {}
        local padV = tonumber(ctx.padV ~= nil and ctx.padV or pad.v) or 0
        local discount = tonumber(ctx.requestedDiscount) or 0.12
        local patience = tonumber(ctx.patience)
        local lockedOut = (ctx.isTradeLockedOut == true) or (ctx.lockedOut == true) or (patience ~= nil and patience <= 0)
        local steepPenalty = math.max(0, (discount - 0.10) * 180)
        local mat = tonumber(axes.materialism) or 50
        -- Greedy traders (materialism >= 75) hold firm strongly, yet keep a real emergent
        -- warm/friendly chance to cave when approval >= 25 or PAD.v >= 15!
        local acceptFloor = (mat >= 75 and (app >= 25 or padV >= 15)) and 12 or 0

        local outcomes = {
            {
                id = "GET_ANNOYED",
                hardLock = lockedOut,
                baseWeight = -30 + ((discount >= 0.22) and 28 or 0) + ((patience ~= nil and patience <= 1) and 24 or 0),
                axes = { aggression = 0.70, forgiveness = -0.50, materialism = 0.25 },
                pad = { v = -0.70, a = 0.45 },
                standing = { approval = -0.60 },
                bond = { estranged = 35, enmity = 50 },
                urgency = { exhausted = 26, busy = 20, injured = 16 },
                strategy = "CHALLENGE", strategyScale = 55,
            },
            {
                id = "ACCEPT_DISCOUNT",
                baseWeight = 48 - steepPenalty + acceptFloor,
                axes = { materialism = -0.85, compassion = 0.50, forgiveness = 0.25 },
                pad = { v = 0.50 },
                standing = { approval = 0.65, respect = 0.30, familiarity = 0.15 },
                bond = { family = 32, lover = 34, friend = 22, estranged = -30, enmity = -45 },
                strategy = "AGREE", strategyScale = 50,
            },
            {
                id = "COUNTER_OFFER",
                baseWeight = 16 + ((discount >= 0.10 and discount <= 0.22) and 14 or 0),
                axes = { sociability = 0.35, materialism = 0.15 },
                pad = { v = 0.15 },
                standing = { approval = 0.25, respect = 0.25 },
                strategy = "NEGOTIATE", strategyScale = 80,
            },
            {
                id = "HOLD_FIRM",
                baseWeight = -8 + steepPenalty * 0.75,
                axes = { materialism = 1.20, compassion = -0.35, aggression = 0.20 },
                pad = { v = -0.25, d = 0.20 },
                standing = { approval = -0.25 },
                urgency = { hungry = 14 },
                strategy = "DEFEND", strategyScale = 45,
            },
        }
        return Flow.ResolveUtilityOutcome(outcomes, makeContextCopy(ctx, axes), seed)
    end

    -- 3. TACTICAL_ASSESS: PUSH_ATTACK | HOLD_CHOKE | FALL_BACK | PANIC_BOLT
    function Flow.ResolveTacticalAssessOutcome(ctx, threat, seed)
        ctx = type(ctx) == "table" and ctx or {}
        threat = type(threat) == "table" and threat or {}
        local axes = resolveAxes(ctx)
        local count = math.max(0, tonumber(threat.threatCount or ctx.threatCount or ctx.nearbyZombies) or 0)
        local hordePen = (count >= 8) and 42 or ((count >= 5) and 16 or 0)
        local smallBonus = (count >= 1 and count <= 3) and 18 or 0

        local outcomes = {
            {
                id = "PUSH_ATTACK",
                baseWeight = -40 + smallBonus - hordePen,
                axes = { bravery = 1.05, aggression = 0.80 },
                pad = { d = 0.55, a = 0.15 },
                urgency = { injured = -40, exhausted = -22 },
                strategy = "CHALLENGE", strategyScale = 60,
            },
            {
                id = "HOLD_CHOKE",
                baseWeight = 16 + ((count >= 1 and count <= 6) and 14 or -12),
                axes = { bravery = 0.45, loyalty = 0.30, aggression = 0.10 },
                pad = { d = 0.20 },
                urgency = { injured = -16, exhausted = -10 },
                strategy = "DEFEND", strategyScale = 75,
            },
            {
                id = "FALL_BACK",
                baseWeight = 10 + (count * 4.5),
                axes = { bravery = -0.45, aggression = -0.25, loyalty = 0.15 },
                pad = { d = -0.25 },
                urgency = { injured = 32, exhausted = 20, hungry = 10 },
                strategy = "REROUTE", strategyScale = 65,
            },
            {
                id = "PANIC_BOLT",
                baseWeight = 20 + (count * 5.5),
                axes = { bravery = -1.25, aggression = -0.50 },
                pad = { d = -0.65, a = 0.30, v = -0.20 },
                urgency = { injured = 28, exhausted = 16 },
                strategy = "WITHDRAW", strategyScale = 70,
            },
        }
        return Flow.ResolveUtilityOutcome(outcomes, makeContextCopy(ctx, axes), seed)
    end

    -- 4. SHARE / FAVOR: SHARE_FREELY | ASK_FOR_SWAP | HESITATE_LOW_STOCK | REFUSE_SELFISH
    function Flow.ResolveShareFavorOutcome(ctx, seed)
        ctx = type(ctx) == "table" and ctx or {}
        local axes = resolveAxes(ctx)
        local lowStock = (ctx.lowStock == true) or (ctx.lowSupplies == true) or (ctx.hungry == true)
        local rel = type(ctx.relationship) == "table" and ctx.relationship or {}
        local app = tonumber(ctx.approval ~= nil and ctx.approval or rel.approval) or 0
        local hardRefuse = (ctx.isHostile == true) or (ctx.hostile == true) or (app <= -35)

        local outcomes = {
            {
                id = "REFUSE_SELFISH",
                hardLock = hardRefuse,
                baseWeight = -5,
                axes = { materialism = 0.65, compassion = -0.85, aggression = 0.35 },
                pad = { v = -0.65 },
                standing = { approval = -0.70 },
                bond = { estranged = 45, enmity = 65, family = -40, lover = -45, friend = -30 },
                strategy = "WITHDRAW", strategyScale = 45,
            },
            {
                id = "SHARE_FREELY",
                baseWeight = 10 + (lowStock and -36 or 0),
                axes = { compassion = 1.05, materialism = -0.85, loyalty = 0.25 },
                pad = { v = 0.50 },
                standing = { approval = 0.65, familiarity = 0.20 },
                bond = { family = 42, lover = 44, friend = 30, estranged = -40, enmity = -55 },
                urgency = { hungry = -28, injured = -12 },
                strategy = "VOLUNTEER", strategyScale = 55,
            },
            {
                id = "ASK_FOR_SWAP",
                baseWeight = -14 + (lowStock and 10 or 0),
                axes = { materialism = 1.25, compassion = -0.20, sociability = 0.15 },
                pad = { v = 0.10 },
                standing = { approval = 0.15, respect = 0.20 },
                strategy = "NEGOTIATE", strategyScale = 85,
            },
            {
                id = "HESITATE_LOW_STOCK",
                baseWeight = -18 + (lowStock and 62 or 0),
                axes = { compassion = 0.25, materialism = 0.20 },
                urgency = { hungry = 32, injured = 18 },
                strategy = "EXPRESS_UNCERTAINTY", strategyScale = 50,
            },
        }
        return Flow.ResolveUtilityOutcome(outcomes, makeContextCopy(ctx, axes), seed)
    end

    -- 5. DISCLOSURE: TELL_TRUTH | PARTIAL_HINT | EVADE_DEFLECT
    function Flow.ResolveDisclosureOutcome(ctx, seed)
        ctx = type(ctx) == "table" and ctx or {}
        local axes = resolveAxes(ctx)
        local rel = type(ctx.relationship) == "table" and ctx.relationship or {}
        local app = tonumber(ctx.approval ~= nil and ctx.approval or rel.approval) or 0
        local rawFam = tonumber(ctx.familiarity ~= nil and ctx.familiarity or rel.familiarity) or 0
        local threshold = tonumber(ctx.threshold or ctx.minFamiliarity) or 20
        local effFam = tonumber(ctx.effectiveFamiliarity)
        if effFam == nil then
            local dt = getDisclosure()
            local traits = ctx.traits or (type(ctx.actor) == "table" and ctx.actor.traits) or nil
            effFam = (dt and type(dt.EffectiveFamiliarity) == "function")
                and dt.EffectiveFamiliarity(rawFam, traits) or rawFam
        end
        local famGap = effFam - threshold
        local hardEvade = (ctx.isHostile == true) or (ctx.hostile == true) or (app <= -15)

        local outcomes = {
            {
                id = "EVADE_DEFLECT",
                hardLock = hardEvade,
                baseWeight = 18 + ((famGap < -10) and 48 or ((famGap < 0) and 22 or -22)),
                axes = { sociability = -0.65, loyalty = 0.40, aggression = 0.20 },
                pad = { v = -0.55 },
                standing = { approval = -0.45 },
                bond = { estranged = 45, enmity = 60, family = -30, lover = -35 },
                urgency = { busy = 16, exhausted = 14 },
                strategy = "PROTECT_SOURCE", strategyScale = 65,
            },
            {
                id = "TELL_TRUTH",
                baseWeight = 12 + ((famGap >= 0) and (28 + math.min(25, famGap * 0.6)) or -30),
                axes = { sociability = 0.70, compassion = 0.25, loyalty = -0.15 },
                pad = { v = 0.45 },
                standing = { approval = 0.55, respect = 0.20 },
                bond = { family = 34, lover = 38, friend = 26, estranged = -35, enmity = -50 },
                strategy = "REVEAL_SOURCE", strategyScale = 65,
            },
            {
                id = "PARTIAL_HINT",
                baseWeight = 22 + ((famGap >= -15 and famGap <= 10) and 24 or 0),
                axes = { sociability = 0.15, loyalty = 0.25 },
                pad = { v = 0.05 },
                standing = { approval = 0.15 },
                strategy = "EXPRESS_UNCERTAINTY", strategyScale = 50,
            },
        }
        return Flow.ResolveUtilityOutcome(outcomes, makeContextCopy(ctx, axes), seed)
    end
end

return GameplayOutcomes
