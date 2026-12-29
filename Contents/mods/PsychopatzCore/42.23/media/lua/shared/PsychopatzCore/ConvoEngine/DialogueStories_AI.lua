-- Autonomous AI choice scoring and filtering slice for DialogueStories_Runtime (E7A).
-- Cohesive <= 125 LOC Boy-Scout slice; Kahlua2-safe Lua 5.1.

local Disclosure = PsychopatzCore and PsychopatzCore.Actors and PsychopatzCore.Actors.DisclosureTraits
    or require "PsychopatzCore/Actors/PsychopatzDisclosureTraits"
local SocialBonds = PsychopatzCore and PsychopatzCore.Actors and PsychopatzCore.Actors.SocialBonds
    or require "PsychopatzCore/Actors/PsychopatzSocialBonds"

local AI = {}

local function isHigh(val)
    if val == "high" then return true end
    local n = tonumber(val)
    return n ~= nil and n >= 0.65
end

local function choiceMatchesContext(Dialogue, choice, ctx, prepared)
    local w = type(choice) == "table" and choice.when or nil
    if type(w) ~= "table" then return true end
    if prepared and type(Dialogue.MatchesPrepared) == "function" then
        return Dialogue.MatchesPrepared(w, prepared) == true
    end
    ctx = type(ctx) == "table" and ctx or {}
    if type(Dialogue.MatchesWhen) == "function" then
        return Dialogue.MatchesWhen(w, ctx, ctx.tokens) == true
    end
    return true
end

function AI.FilterChoices(Dialogue, choices, ctx, prepared)
    if type(choices) ~= "table" or #choices == 0 then return nil end
    local needsPrep = false
    for i = 1, #choices do
        if type(choices[i]) == "table" and type(choices[i].when) == "table" then
            needsPrep = true; break
        end
    end
    if needsPrep and not prepared and type(Dialogue.PrepareContext) == "function" then
        prepared = Dialogue.PrepareContext(ctx, type(ctx) == "table" and ctx.tokens or nil)
    end
    local out = nil
    for i = 1, #choices do
        if not choiceMatchesContext(Dialogue, choices[i], ctx, prepared) then
            if not out then
                out = {}
                for j = 1, i - 1 do out[#out + 1] = choices[j] end
            end
        elseif out then
            out[#out + 1] = choices[i]
        end
    end
    return out or choices
end

function AI.ScoreChoiceForActor(choice, actor, ctx)
    local bias = type(choice.aiBias) == "table" and choice.aiBias or nil
    if not bias then return 1 end
    local score = 0
    local pers = (type(actor) == "table" and (type(actor.personality) == "table" and actor.personality
        or type(actor.disposition) == "table" and actor.disposition)) or {}
    local _, _, isForth, isGuard = Disclosure.EffectiveFamiliarity(0, actor and actor.traits or nil)
    local rel = type(ctx and ctx.relationship) == "table" and ctx.relationship or {}
    local approval = tonumber((ctx and ctx.approval) or rel.approval) or 0
    local respect = tonumber((ctx and ctx.respect) or rel.respect) or 0
    local rawBond = (ctx and ctx.bond) or rel.bond
    local bondDesc = (type(rawBond) == "table" and SocialBonds.Describe)
        and SocialBonds.Describe(rawBond, nil, { approval = approval, respect = respect }) or nil
    local bondClass = (bondDesc and bondDesc.bondClass)
        or string.lower(tostring((ctx and ctx.bondClass) or (type(rawBond) == "string" and rawBond) or "none"))
    local relBond = (bondDesc and bondDesc.relBond)
        or string.lower(tostring((ctx and ctx.relBond) or (type(rawBond) == "string" and rawBond) or ""))
    local isEstranged = (bondDesc and bondDesc.isEstranged == true) or (ctx and ctx.isEstranged == true)
    local quadrant = string.lower(tostring((ctx and ctx.relationQuadrant) or ""))
    if quadrant == "" then
        if approval >= 10 and respect >= 10 then quadrant = "admire"
        elseif approval >= 10 and respect <= -10 then quadrant = "pity"
        elseif approval <= -10 and respect >= 10 then quadrant = "fear"
        elseif approval <= -10 and respect <= -10 then quadrant = "despise" end
    end
    local style = string.lower(tostring((actor and actor.socialStyle) or (ctx and ctx.socialStyle) or ""))
    local cStyle = string.lower(tostring((actor and actor.combatStyle) or (ctx and (ctx.combatStyle or ctx.combatReactionStyle)) or ""))
    local mood = string.lower(tostring((ctx and ctx.mood) or ""))
    local curFeeling = string.lower(tostring((ctx and ctx.feeling) or ""))
    local curFeelingFam = string.lower(tostring((ctx and ctx.feelingFamily) or ""))

    for k, w in pairs(bias) do
        local weight = tonumber(w) or 0
        if k == "forthcoming" and isForth then score = score + weight
        elseif (k == "guarded" or k == "withdrawn") and isGuard then score = score + weight
        elseif k == "family" and (bondClass == "family" and not isEstranged) then score = score + weight
        elseif k == "estranged" and isEstranged then score = score + weight
        elseif k == "lover" and (bondClass == "lover" and relBond ~= "ex_lover") then score = score + weight
        elseif k == "nemesis" and (relBond == "nemesis" or bondClass == "enmity") then score = score + weight
        elseif k == "friend" and (bondClass == "friend" or relBond == "friend" or approval >= 20) then score = score + weight
        elseif k == "rival" and (relBond == "rival" or bondClass == "enmity" or approval <= -15) then score = score + weight
        elseif k == "admire" and quadrant == "admire" then score = score + weight
        elseif k == "fear" and (quadrant == "fear" or curFeeling == "afraid") then score = score + weight
        elseif k == "despise" and (quadrant == "despise" or curFeeling == "disgust") then score = score + weight
        elseif curFeeling ~= "" and k == curFeeling then score = score + weight
        elseif curFeelingFam ~= "" and k == curFeelingFam then score = score + weight
        elseif k == "stressed" and (mood == "stressed" or (ctx and ctx.injured == true)) then score = score + weight
        elseif k == "shaken" and (mood == "panicked" or cStyle == "shaken") then score = score + weight
        elseif k == "warm" and (style == "warm" or style == "friendly" or style == "protective") then score = score + weight
        elseif k == "hostile" and (style == "hostile" or cStyle == "hostile") then score = score + weight
        elseif k == "tactical" and (cStyle == "tactical" or (actor and actor.roleID == "guard")) then score = score + weight
        elseif k == "caution" and (pers.caution == "high" or isGuard or pers.bravery == "low" or (tonumber(pers.caution) or 0) >= 0.65) then score = score + weight
        elseif isHigh(pers[k]) then score = score + weight end
    end
    return score
end

return AI
