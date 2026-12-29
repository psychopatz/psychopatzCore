-- Single Coherent State Projector owned by PsychopatzCore.Feeling (E5).
-- Derives { feeling, feelingFamily, feelingIntensity, legacyMood, stance,
-- route, isCutoff, canSmallTalk } from ONE canonical formula so route, PAD,
-- unresolved grievance, feeling, legacyMood, and stance never contradict.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero hot-path closures).

local Coherent = {}

local function normLower(v)
    if type(v) ~= "string" then return "" end
    local s = string.lower(v)
    s = string.gsub(s, "^%s+", "")
    return (string.gsub(s, "%s+$", ""))
end

-- Strict pure projection from canonical (feeling, feelingIntensity) + physical tired -> legacyMood.
-- Guarantees:
--   * angry|disgust (strong) -> "fed_up"
--   * annoyed|angry|disgust (mild-moderate) -> "annoyed"
--   * suspicious NEVER maps to "fed_up" (active/moderate -> "annoyed", fresh baseline mild -> "calm")
--   * happy|grateful -> "cheerful"
--   * tired (when not aversive) -> "tired"
--   * fresh approval=0 calm NPC without grievance or negative physical state -> "calm"
function Coherent.ProjectLegacyMood(feeling, feelingIntensity, opts)
    opts = type(opts) == "table" and opts or {}
    local f = normLower(feeling or "calm")
    local inten = normLower(feelingIntensity or "mild")

    if (f == "angry" or f == "disgust") and inten == "strong" then
        return "fed_up"
    end
    if f == "angry" or f == "disgust" or f == "annoyed" then
        return "annoyed"
    end
    if f == "suspicious" then
        local hasOffense = (opts.hasOffense == true)
            or (type(opts.gist) == "table" and opts.gist.unresolvedOffense ~= nil and opts.gist.unresolvedOffense ~= "")
        local app = tonumber(opts.approval) or 0
        local pv = tonumber(opts.padV)
        if inten == "moderate" or inten == "strong" or hasOffense or app <= -15 or (pv ~= nil and pv <= -15) then
            return "annoyed"
        end
        return "calm"
    end
    if f == "happy" or f == "grateful" then
        return "cheerful"
    end
    if (f == "flirty" or f == "proud") and (inten == "moderate" or inten == "strong") then
        return "cheerful"
    end
    if opts.tired == true or normLower(opts.mood or "") == "tired" then
        return "tired"
    end
    return "calm"
end

function Coherent.Attach(Feeling, PAD, Personality)
    function Feeling.ProjectLegacyMood(feeling, feelingIntensity, opts)
        return Coherent.ProjectLegacyMood(feeling, feelingIntensity, opts)
    end

    -- Single canonical state projector across Core, ProjectHoomans, DynamicTrading, and sandbox_worker.
    function Feeling.ProjectCoherentState(pad, gist, rel, bond, actor, opts)
        opts = type(opts) == "table" and opts or {}
        rel = type(rel) == "table" and rel or (type(opts.relationship) == "table" and opts.relationship or {})
        gist = type(gist) == "table" and gist or (type(opts.gist) == "table" and opts.gist or nil)
        bond = type(bond) == "table" and bond or (type(rel.bond) == "table" and rel.bond or (type(opts.bond) == "table" and opts.bond or {}))
        actor = type(actor) == "table" and actor or (type(opts.actor) == "table" and opts.actor or opts.speakerActor)

        local padTbl = type(pad) == "table" and pad or (type(opts.pad) == "table" and opts.pad or nil)
        local padV = (padTbl and tonumber(padTbl.v)) or tonumber(opts.padV)
        local hasOffense = type(gist) == "table" and gist.unresolvedOffense ~= nil and gist.unresolvedOffense ~= ""

        local approval = tonumber(opts.approval ~= nil and opts.approval or rel.approval) or 0
        local respect = tonumber(opts.respect ~= nil and opts.respect or rel.respect) or 0
        local familiarity = tonumber(opts.effectiveFamiliarity or opts.familiarity or rel.familiarity) or 0
        local trust = tonumber(opts.trust ~= nil and opts.trust or rel.trust) or 0
        local hostilityCount = tonumber(opts.hostilityCount ~= nil and opts.hostilityCount or rel.hostilityCount)
            or (type(gist) == "table" and tonumber(gist.offenseCount)) or 0
        local relState = normLower(opts.relationshipState or rel.state or "")
        local relTier = normLower(opts.relationshipTier or opts.relTier or "")
        local bondClass = normLower(opts.bondClass or bond.bondClass or bond.class or "")
        local isEstranged = (opts.isEstranged == true) or (bond.isEstranged == true) or (bond.estranged == true)

        local role = normLower(opts.role or opts.roleID or opts.actorRole
            or (type(actor) == "table" and (actor.role or actor.archetypeID)) or "")
        local arch = normLower(opts.archetype or opts.archetypeID
            or (type(actor) == "table" and actor.archetypeID) or "")
        local isTrader = (opts.isTrader == true) or (type(actor) == "table" and actor.isTrader == true)
            or role == "trader" or role == "merchant" or arch == "trader"
        local isBandit = (role == "bandit" or role == "raider" or arch == "bandit" or arch == "raider")
        local isLooter = (role == "looter" or arch == "looter")
        local truce = (opts.truce == true or opts.ceasefireActive == true)
        local style = normLower(opts.socialStyle or (type(actor) == "table" and actor.socialStyle) or "")

        -- 1. Resolve canonical (feeling, feelingFamily, feelingIntensity)
        local feeling, feelingFamily, feelingIntensity
        if opts.feeling and Feeling.IsValid(opts.feeling) then
            feeling = Feeling.Normalize(opts.feeling)
            feelingFamily = Feeling.FamilyOf(feeling)
            feelingIntensity = Feeling.NormalizeIntensity(opts.feelingIntensity, "mild")
        elseif padTbl and padV ~= nil and (math.abs(padV) >= 14 or hasOffense or opts.hasActivePAD == true) then
            local axes = {}
            if actor and Personality and type(Personality.Resolve) == "function" then
                local prof = Personality.Resolve(actor, opts)
                axes = type(prof) == "table" and prof.axes or {}
            end
            local proj = PAD.Project(padTbl, axes, opts, opts.hintFeeling, gist)
            feeling = proj.feeling
            feelingFamily = Feeling.FamilyOf(feeling)
            feelingIntensity = proj.feelingIntensity
        elseif type(opts.feelingFamily) == "string" and opts.feelingFamily ~= "" then
            local ff = normLower(opts.feelingFamily)
            feelingFamily = (ff == "positive" or ff == "vulnerable" or ff == "aversive" or ff == "baseline") and ff or "baseline"
            feeling = (feelingFamily == "positive" and "happy")
                or (feelingFamily == "aversive" and "annoyed")
                or (feelingFamily == "vulnerable" and "sad")
                or "calm"
            feelingIntensity = Feeling.NormalizeIntensity(opts.feelingIntensity, "mild")
        else
            if hostilityCount >= 3 or approval <= -50 or relState == "enemy" then
                feeling = (respect <= -35) and "disgust" or "angry"
                feelingIntensity = (approval <= -70 or hostilityCount >= 3) and "strong" or "moderate"
            elseif hasOffense or hostilityCount >= 1 or approval <= -20 or trust <= -15 then
                feeling = (hasOffense and gist.offenseSeverity == "severe") and "angry" or "annoyed"
                feelingIntensity = (hasOffense or approval <= -35) and "moderate" or "mild"
            elseif opts.panicked == true or opts.threatened == true then
                feeling, feelingIntensity = "afraid", "strong"
            elseif opts.grieving == true then
                feeling, feelingIntensity = "sad", "strong"
            elseif opts.injured == true then
                feeling, feelingIntensity = "annoyed", "moderate"
            elseif approval >= 55 and familiarity >= 35 then
                feeling, feelingIntensity = "happy", (approval >= 75) and "strong" or "moderate"
            elseif approval >= 25 then
                feeling, feelingIntensity = "happy", "mild"
            else
                feeling, feelingIntensity = "calm", "mild"
            end
            feelingFamily = Feeling.FamilyOf(feeling)
        end

        -- 2. Strict legacyMood projection (NEVER suspicious(moderate) + fed_up; fresh approval=0 -> calm)
        local legacyMood = Coherent.ProjectLegacyMood(feeling, feelingIntensity, {
            hasOffense = hasOffense,
            gist = gist,
            approval = approval,
            padV = padV,
            tired = opts.tired == true,
            mood = opts.mood,
        })

        -- 3. Cutoff & route coherence
        local isCutoff = (opts.isCutoff == true or opts.hostileCutoff == true)
            or ((not truce) and (
                (padV ~= nil and padV <= -70)
                or approval <= -40
                or (hasOffense and gist.offenseSeverity == "severe" and hostilityCount >= 2 and legacyMood == "fed_up")
            ))

        local isHostileRoute = (not truce) and (
            opts.route == "hostile_inline"
            or opts.hostile == true
            or (type(actor) == "table" and actor.hostile == true)
            or rel.hostile == true
            or relState == "enemy"
            or (isBandit and approval < 20)
            or (isLooter and approval < 10)
            or approval <= -35
            or isCutoff
        )

        local route
        if isHostileRoute then
            route = "hostile_inline"
        elseif opts.route == "trader_conversation" or isTrader then
            route = "trader_conversation"
        elseif type(opts.route) == "string" and opts.route ~= "" then
            route = opts.route
        else
            route = "full_conversation"
        end

        -- 4. Stance with hard coherence invariants:
        --    unresolvedOffense | PAD.v <= -20 | isCutoff | hostile_inline ALWAYS yields "negative".
        local hardNegative = hasOffense
            or (padV ~= nil and padV <= -20)
            or isCutoff
            or (route == "hostile_inline")
            or rel.hostile == true
            or opts.hostile == true
            or isEstranged
            or bondClass == "enmity"
            or relState == "enemy" or relState == "rival"
            or relTier == "hostile" or relTier == "wary"
            or approval <= -15 or trust <= -10

        local stance
        if hardNegative then
            stance = "negative"
        else
            local explicit = type(opts.stance) == "string" and normLower(opts.stance) or nil
            if explicit == "positive" or explicit == "neutral" or explicit == "negative" then
                stance = explicit
            elseif relTier == "friendly" or relTier == "trusted" or relTier == "ally" then
                stance = "positive"
            elseif (style == "warm" or style == "friendly" or style == "protective")
                and (
                    (opts.approval == nil and rel.approval == nil and trust == 0)
                    or approval >= 10 or familiarity >= 15 or trust >= 10
                )
            then
                stance = "positive"
            elseif style == "hostile" then
                stance = "negative"
            elseif (bondClass == "family" or bondClass == "lover" or bondClass == "friend") and approval >= 0 then
                stance = "positive"
            elseif trust >= 20 or approval >= 20 or familiarity >= 35 then
                stance = "positive"
            elseif style == "guarded" or style == "withdrawn" or style == "cautious" then
                stance = "negative"
            elseif opts.personalityAggression == "high" and familiarity < 25 then
                stance = "negative"
            elseif opts.personalitySociability == "high" and familiarity >= 10 then
                stance = "positive"
            elseif feelingFamily == "positive" and (padV == nil or padV >= 16) then
                stance = "positive"
            elseif feelingFamily == "aversive" and legacyMood ~= "calm" then
                stance = "negative"
            else
                stance = "neutral"
            end
        end

        local canSmallTalk = (not isCutoff)
            and (route ~= "hostile_inline")
            and (not hasOffense)
            and (padV == nil or padV > -25)
            and (legacyMood ~= "fed_up")

        return {
            feeling = feeling,
            feelingFamily = feelingFamily,
            feelingIntensity = feelingIntensity,
            legacyMood = legacyMood,
            stance = stance,
            route = route,
            isCutoff = isCutoff,
            canSmallTalk = canSmallTalk,
        }
    end
end

return Coherent
