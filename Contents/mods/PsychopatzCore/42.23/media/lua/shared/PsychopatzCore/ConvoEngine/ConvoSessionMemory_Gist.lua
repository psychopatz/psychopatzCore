-- Compact 8-field ConversationGist + consolidated memoryBank write-through.
-- Internal cohesive slice attached directly onto ConvoSessionMemory (MAX_TRACKED_ACTORS = 128).
-- Kahlua2 / Lua 5.1 safe (zero bare table.sort, zero OnTick, zero new ModStorage schemas).

local Retention = require "PsychopatzCore/Actors/PsychopatzSocialRetention"

local SEVERITY_RANK = { mild = 1, moderate = 2, severe = 3 }

local DEFAULT_OFFENSE_REFS = {
    vile_harassment = "the sick garbage you just said",
    hate_speech = "the filthy garbage you threw at me",
    profanity = "the way you mouthed off at me",
    threat = "threatening me like that",
    assault = "putting hands on me earlier",
    betrayal = "leaving me hanging back there",
    ripoff = "trying to short me on that deal",
}

local DEFAULT_GOOD_DEED_REFS = {
    healed_me = "patching me up",
    shared_food = "sharing supplies with me",
    saved_in_combat = "pulling me out of that mess",
    fair_trade = "giving me a fair shake",
    sincere_comfort = "checking in on me earlier",
}

local MAJOR_GOOD_DEEDS = {
    healed_me = true,
    shared_food = true,
    saved_in_combat = true,
}

local function cleanStr(value, maxLen)
    if value == nil then return nil end
    local s = tostring(value)
    if s == "" then return nil end
    maxLen = tonumber(maxLen) or 96
    if #s > maxLen then s = string.sub(s, 1, maxLen) end
    return s
end

local function gistKey(actorID, targetKey)
    local a = cleanStr(actorID, 128)
    if not a then return nil end
    return a .. "::" .. (cleanStr(targetKey, 128) or "player:local")
end

return function(Memory)
    Memory._gists = Memory._gists or {}
    Memory._gistOrder = Memory._gistOrder or {}

    local function touchGistOrder(key)
        local order = Memory._gistOrder
        for i = 1, #order do
            if order[i] == key then table.remove(order, i); break end
        end
        order[#order + 1] = key
        while #order > Memory.MAX_TRACKED_ACTORS do
            local oldest = table.remove(order, 1)
            if oldest then Memory._gists[oldest] = nil end
        end
    end

    function Memory.GetGist(actorID, targetKey)
        local key = gistKey(actorID, targetKey)
        return key and Memory._gists[key] or nil
    end

    function Memory.CountGists() return #Memory._gistOrder end

    function Memory.UpdateGist(actorID, targetKey, patch)
        local key = gistKey(actorID, targetKey)
        if not key or type(patch) ~= "table" then return nil end

        local g = Memory._gists[key]
        if not g then
            g = {
                lastTone = "neutral", unresolvedOffense = nil, offenseCount = 0,
                offenseSeverity = nil, offenseRef = nil, playerStance = "neutral",
                lastGoodTurnTag = nil, lastGoodTurnRef = nil, tension = 0, updatedAtHours = 0,
            }
            Memory._gists[key] = g
        end
        touchGistOrder(key)

        local off = cleanStr(patch.unresolvedOffense or patch.offense, 48)
        if off then
            local prevSev = SEVERITY_RANK[g.offenseSeverity or ""] or 0
            local nextSevStr = cleanStr(patch.offenseSeverity or patch.severity, 16) or "moderate"
            local nextSev = SEVERITY_RANK[nextSevStr] or 2
            if nextSev >= prevSev or not g.unresolvedOffense then
                g.unresolvedOffense = off
                g.offenseSeverity = nextSevStr
                g.offenseRef = cleanStr(patch.offenseRef, 80) or DEFAULT_OFFENSE_REFS[off] or "what you said earlier"
            end
            g.offenseCount = tonumber(patch.offenseCount) or ((tonumber(g.offenseCount) or 0) + 1)
            local bump = tonumber(patch.tensionDelta) or (nextSev == 3 and 45 or (nextSev == 2 and 25 or 12))
            g.tension = math.max(0, math.min(100, (tonumber(g.tension) or 0) + bump))
            g.lastTone = cleanStr(patch.lastTone, 24) or "hostile"
            g.playerStance = cleanStr(patch.playerStance, 24) or "antagonistic"
        end

        if patch.apologyAccepted == true or patch.resolveStep == true then
            g.tension = math.max(0, (tonumber(g.tension) or 0) - (tonumber(patch.tensionDrop) or 28))
            g.offenseCount = math.max(0, (tonumber(g.offenseCount) or 0) - 1)
            g.lastTone = (g.offenseCount == 0 and g.tension <= 20) and "neutral" or "apologetic"
            g.playerStance = "polite"
            if g.offenseCount <= 0 and g.tension <= 20 then
                g.unresolvedOffense, g.offenseSeverity, g.offenseRef = nil, nil, nil
            end
        elseif patch.clearOffense == true then
            g.unresolvedOffense, g.offenseCount, g.offenseSeverity, g.offenseRef = nil, 0, nil, nil
            g.tension = math.min(tonumber(g.tension) or 0, 15)
        end

        local goodTag = cleanStr(patch.lastGoodTurnTag or patch.goodTurnTag, 48)
        if goodTag then
            g.lastGoodTurnTag = goodTag
            g.lastGoodTurnRef = cleanStr(patch.lastGoodTurnRef or patch.goodTurnRef, 80)
                or DEFAULT_GOOD_DEED_REFS[goodTag] or "helping me out earlier"
            g.tension = math.max(0, (tonumber(g.tension) or 0) - (tonumber(patch.tensionDrop) or 15))
            if not g.unresolvedOffense then
                g.lastTone = cleanStr(patch.lastTone, 24) or "warm"
                g.playerStance = cleanStr(patch.playerStance, 24) or "cooperative"
            end
        end

        if not off and not goodTag then
            if patch.lastTone then g.lastTone = cleanStr(patch.lastTone, 24) or g.lastTone end
            if patch.playerStance then g.playerStance = cleanStr(patch.playerStance, 24) or g.playerStance end
            if tonumber(patch.tension) ~= nil then g.tension = math.max(0, math.min(100, tonumber(patch.tension))) end
        end
        if tonumber(patch.updatedAtHours or patch.worldAgeHours) ~= nil then
            g.updatedAtHours = tonumber(patch.updatedAtHours or patch.worldAgeHours)
        end
        return g
    end

    function Memory.ClearChatKeepGist(workingOrActorID, actorIDOrTargetKey, maybeTargetKey)
        local working, actorID, targetKey
        if type(workingOrActorID) == "table" or (workingOrActorID == nil and actorIDOrTargetKey ~= nil) then
            working, actorID, targetKey = workingOrActorID, actorIDOrTargetKey, maybeTargetKey
        else
            actorID, targetKey = workingOrActorID, actorIDOrTargetKey
        end
        if type(working) == "table" then
            working.turnHistory = {}
            working.suspended = nil
        end
        return Memory.GetGist(actorID, targetKey)
    end

    -- Compacts ONLY significant grievances (moderate/severe) or major good deeds into
    -- PsychopatzSocial.memoryBank via consolidationKey. Small talk NEVER writes!
    function Memory.CompactGistToSocial(actorID, targetKey, socialState, nowHours)
        if type(socialState) ~= "table" then return false, "social_state_required" end
        local g = Memory.GetGist(actorID, targetKey)
        if not g then return false, "no_gist" end

        local normTarget = cleanStr(targetKey, 128) or "player:local"
        local now = tonumber(nowHours) or tonumber(g.updatedAtHours) or 0
        local lastRes = nil
        if g.unresolvedOffense and (g.offenseSeverity == "moderate" or g.offenseSeverity == "severe") then
            local isSevere = (g.offenseSeverity == "severe")
            local cKey = "grievance:" .. tostring(g.unresolvedOffense) .. ":" .. normTarget
            lastRes = Retention.ConsolidateOrInsertMemory(socialState, {
                id = "gist:" .. cKey .. ":" .. tostring(math.floor(now * 10)),
                type = "social_" .. tostring(g.unresolvedOffense),
                aboutKey = normTarget, createdAt = now,
                retentionClass = Retention.SHORT, decayPerDay = isSevere and 1.0 or 1.5,
                salience = isSevere and 160 or 115,
                approvalEffect = isSevere and -12 or -6, respectEffect = isSevere and -8 or -4,
                familiarityEffect = 0, sourceMode = "direct", consolidationKey = cKey,
                tags = { offense = g.unresolvedOffense, severity = g.offenseSeverity, offenseRef = g.offenseRef, offenseCount = g.offenseCount },
            }, {
                worldAgeHours = now, consolidate = true,
                maxConsolidatedApproval = isSevere and -36 or -18,
                maxConsolidatedRespect = isSevere and -24 or -12,
            })
        elseif g.lastGoodTurnTag and MAJOR_GOOD_DEEDS[g.lastGoodTurnTag] then
            local cKey = "good_deed:" .. tostring(g.lastGoodTurnTag) .. ":" .. normTarget
            lastRes = Retention.ConsolidateOrInsertMemory(socialState, {
                id = "gist:" .. cKey .. ":" .. tostring(math.floor(now * 10)),
                type = "social_" .. tostring(g.lastGoodTurnTag),
                aboutKey = normTarget, createdAt = now,
                retentionClass = Retention.LONG, decayPerDay = 0.08, salience = 145,
                approvalEffect = 10, respectEffect = 6, familiarityEffect = 2,
                sourceMode = "direct", consolidationKey = cKey,
                tags = { goodDeed = g.lastGoodTurnTag, goodDeedRef = g.lastGoodTurnRef },
            }, {
                worldAgeHours = now, consolidate = true,
                maxConsolidatedApproval = 30, maxConsolidatedRespect = 18,
            })
        else
            return false, "not_significant"
        end
        local wrote = (type(lastRes) == "table" and (lastRes.status == "inserted" or lastRes.status == "consolidated"))
        return wrote, lastRes
    end

    function Memory.ClearActorGist(actorID, targetKey)
        local a = cleanStr(actorID, 128)
        if not a then return end
        if targetKey then
            local k = gistKey(a, targetKey)
            Memory._gists[k] = nil
            for i = #Memory._gistOrder, 1, -1 do
                if Memory._gistOrder[i] == k then table.remove(Memory._gistOrder, i); break end
            end
            return
        end
        local prefix = a .. "::"
        for i = #Memory._gistOrder, 1, -1 do
            local k = Memory._gistOrder[i]
            if string.sub(k, 1, #prefix) == prefix then
                Memory._gists[k] = nil; table.remove(Memory._gistOrder, i)
            end
        end
    end
end
