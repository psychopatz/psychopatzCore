-- Live PsychopatzSocialPromises hook for TurnPipeline identity, gift, and micro-favor turns (E7A).
-- Cohesive <= 125 LOC slice; wires quirk/need micro-favors (48h TTL, max 1 per pair)
-- and cross-NPC alias contradiction detection (`lie_caught` across <= 4 direct peers).
-- Kahlua2-safe Lua 5.1; 0 OnTick.

local Promises = require "PsychopatzCore/Actors/PsychopatzSocialPromises"

local TurnPromises = {}

local function extractClaimedName(ir, rawText, ctx)
    if type(ctx.claimedName) == "string" and ctx.claimedName ~= "" then return ctx.claimedName end
    if type(ir) == "table" then
        local sl = type(ir.slots) == "table" and ir.slots or nil
        if sl then
            local cand = sl.playerName or sl.claimedName or sl.name or sl.personName
            local v = type(cand) == "table" and cand.value or cand
            if type(v) == "string" and v ~= "" then return v end
        end
    end
    local raw = tostring(rawText or "")
    local m = string.match(raw, "[Mm]y name is%s+([%a%-']+)")
        or string.match(raw, "[Ii]'?m%s+([%a%-']+)")
        or string.match(raw, "[Cc]all me%s+([%a%-']+)")
    return m
end

local function isIdentityClaimTurn(ir, rawText, ctx)
    if type(ctx.claimedName) == "string" and ctx.claimedName ~= "" then return true end
    if type(ir) == "table" then
        local intent = string.upper(tostring(ir.intent or ""))
        local act = string.upper(tostring(ir.speechAct or ""))
        if intent == "IDENTITY_CLAIM" or intent == "INTRODUCE" or act == "INTRODUCE" or act == "IDENTITY_CLAIM" then
            return true
        end
        if type(ir.socialContext) == "table" and ir.socialContext.identityClaim == true then
            return true
        end
    end
    local low = string.lower(tostring(rawText or ""))
    return string.find(low, "my name is ", 1, true) ~= nil
        or string.find(low, "call me ", 1, true) ~= nil
end

local function isGiftOrDeliveryTurn(ir, ctx)
    if ctx.fulfillPromise == true or (type(ctx.deliveredItemTag) == "string" and ctx.deliveredItemTag ~= "") then
        return true
    end
    if type(ir) == "table" then
        local intent = string.upper(tostring(ir.intent or ""))
        local act = string.upper(tostring(ir.speechAct or ""))
        if intent == "GIFT" or act == "GIFT" or intent == "OFFER" or intent == "PEACE_OFFERING" then
            return true
        end
    end
    return false
end

function TurnPromises.EvaluatePostDecision(rawText, ir, ctx, out)
    if type(ctx) ~= "table" or type(ctx.actor) ~= "table" then return nil end
    local actor = ctx.actor
    local exts = type(actor.social) == "table" and actor.social.extensions or nil
    local hasActivePromise = (type(exts) == "table" and type(exts.activePromises) == "table")
    local hasExplicit = (type(ctx.claimedName) == "string" and ctx.claimedName ~= "")
        or ctx.fulfillPromise == true or ctx.offerMicroFavor == true
        or (type(ctx.deliveredItemTag) == "string" and ctx.deliveredItemTag ~= "")
    local intent = (type(ir) == "table") and string.upper(tostring(ir.intent or "")) or ""
    local act = (type(ir) == "table") and string.upper(tostring(ir.speechAct or "")) or ""
    local mayBeIdentity = hasExplicit or intent == "IDENTITY_CLAIM" or intent == "INTRODUCE"
        or act == "INTRODUCE" or act == "IDENTITY_CLAIM"
        or (type(ir) == "table" and type(ir.socialContext) == "table" and ir.socialContext.identityClaim == true)
    if not hasExplicit and not hasActivePromise and not mayBeIdentity then
        -- Zero-alloc fast-path: skip string.lower on 99% of normal turns.
        if type(rawText) ~= "string" then return nil end
        if string.find(rawText, "name", 1, true) == nil and string.find(rawText, "Name", 1, true) == nil
            and string.find(rawText, "call", 1, true) == nil and string.find(rawText, "Call", 1, true) == nil
        then
            return nil
        end
        local low = string.lower(rawText)
        if string.find(low, "my name is ", 1, true) == nil and string.find(low, "call me ", 1, true) == nil then
            return nil
        end
    end
    local pKey = tostring(ctx.playerKey or ctx.targetKey or "player:local")
    local nowH = tonumber(ctx.worldAgeHours or ctx.now) or 0

    -- 1. Cross-NPC alias contradiction detection on identity claims (<= 4 direct peers).
    if isIdentityClaimTurn(ir, rawText, ctx) then
        local claimed = extractClaimedName(ir, rawText, ctx)
        if type(claimed) == "string" and claimed ~= "" then
            local contr = Promises.CheckAliasContradiction(actor, pKey, claimed, {
                roster = ctx.roster,
                nowHours = nowH,
            })
            if type(contr) == "table" and contr.contradicted == true then
                local sc = PsychopatzCore and PsychopatzCore.SocialConsequences or nil
                if sc and type(sc.ApplyAndRipple) == "function" then
                    sc.ApplyAndRipple(actor, pKey, "lie_caught", { roster = ctx.roster, nowHours = nowH })
                end
                local sm = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.SessionMemory or nil
                local aID = tostring(ctx.actorID or ctx.npcID or actor.actorID or actor.id or "")
                if sm and aID ~= "" and type(sm.UpdateGist) == "function" then
                    sm.UpdateGist(aID, pKey, {
                        offense = "lie_caught", severity = "moderate",
                        offenseRef = "giving different names to my people",
                        worldAgeHours = nowH,
                    })
                end
                local feel = PsychopatzCore and PsychopatzCore.Feeling or nil
                if feel and aID ~= "" and type(feel.PushImpulse) == "function" then
                    feel.PushImpulse(actor, pKey, {
                        actor = actor, actorID = aID, dV = -26, dA = 20, dD = 8,
                        hintFeeling = "suspicious", reason = "promise:lie_caught", worldAgeHours = nowH,
                    })
                end
                out.aliasContradiction = contr
                out.reply = contr.line
                return contr
            else
                Promises.RecordPlayerClaim(actor, pKey, claimed, false, nowH)
            end
        end
    end

    -- 2. Active micro-favor promise fulfillment on matching gift/delivery turns.
    if isGiftOrDeliveryTurn(ir, ctx) then
        local active = Promises.GetActivePromise(actor, pKey)
        if type(active) == "table" then
            local tag = string.lower(tostring(ctx.deliveredItemTag or ""))
            local rawLow = string.lower(tostring(rawText or ""))
            local matchesTag = (ctx.fulfillPromise == true)
                or (tag ~= "" and tag == string.lower(tostring(active.itemTag or "")))
                or (active.itemTag and string.find(rawLow, string.lower(tostring(active.itemTag)), 1, true) ~= nil)
            if matchesTag then
                local okF, fulRes = Promises.FulfillPromise(actor, pKey, { roster = ctx.roster, nowHours = nowH })
                if okF and type(fulRes) == "table" then
                    out.promiseFulfilled = fulRes
                    out.reply = fulRes.text
                    return fulRes
                end
            end
        end
    end

    -- 3. Quirk/need micro-favor offer on ASK_FOR_SUPPLIES_OR_FAVOR or explicit request.
    local wantOffer = ctx.offerMicroFavor == true
        or (type(out.actionResult) == "table" and out.actionResult.utilityOutcome == "ASK_FOR_SUPPLIES_OR_FAVOR")
    if wantOffer and not Promises.GetActivePromise(actor, pKey) then
        local prom, line = Promises.OfferMicroFavor(actor, pKey, ctx.favorGoalAspect or "trust", {
            nowHours = nowH, quirk = ctx.quirk or actor.quirk, injured = ctx.injured == true,
        })
        if prom then
            out.promiseOffered = prom
            if type(line) == "string" and line ~= "" then out.reply = line end
            return prom
        end
    end

    return nil
end

return TurnPromises
