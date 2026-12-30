-- Shared provider-neutral gift valuation & preference disposition helper.
-- Uses MarketSense intrinsic values/tags when available; degrades cleanly
-- to neutral disposition otherwise. Zero ProjectHoomans dependency.
-- Kahlua2 / Lua 5.1 safe.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Actors = rawget(PsychopatzCore, "Actors") or {}

local GiftService = PsychopatzCore.ActorGiftService or {}
PsychopatzCore.ActorGiftService = GiftService

GiftService.VERSION = 1

local DISPOSITION_MULTIPLIER = {
    love = 1.6,
    like = 1.25,
    neutral = 1.0,
    dislike = -0.75,
    unknown = 0.0,
}

local function marketSense()
    return rawget(_G, "MarketSense")
end

local function hasTag(tags, target)
    if type(tags) ~= "table" then return false end
    local needle = string.lower(tostring(target or ""))
    if tags[needle] == true then return true end
    for i = 1, #tags do
        if string.lower(tostring(tags[i] or "")) == needle then
            return true
        end
    end
    return false
end

function GiftService.InspectItem(itemType)
    local fullType = tostring(itemType or "")
    if fullType == "" then return nil end
    local ms = marketSense()
    local baseValue = 1
    local category = nil
    local tags = nil
    local displayName = string.gsub(fullType, "^[^%.]+%.", "")
    if ms and type(ms.GetItem) == "function" then
        local ok, fact = pcall(ms.GetItem, fullType)
        if ok and type(fact) == "table" then
            baseValue = math.max(0.25, tonumber(fact.baseValue or fact.value) or 1)
            category = fact.category or fact.primary
            tags = fact.tags
            if type(fact.displayName) == "string" and fact.displayName ~= "" then
                displayName = fact.displayName
            end
        end
    end
    return {
        fullType = fullType,
        displayName = displayName,
        baseValue = baseValue,
        category = category,
        tags = tags,
    }
end

function GiftService.EvaluateDisposition(itemType, actorProfile)
    local info = GiftService.InspectItem(itemType)
    if not info then
        return {
            disposition = "unknown",
            multiplier = 0.0,
            approvalDelta = 0,
            respectDelta = 0,
            familiarityDelta = 0,
            moraleDelta = 0,
            item = nil,
        }
    end
    local profile = type(actorProfile) == "table" and actorProfile or {}
    local likes = profile.likedTags or profile.likes
    local dislikes = profile.dislikedTags or profile.dislikes
    local disposition = "neutral"
    if info.tags and dislikes then
        for i = 1, #dislikes do
            if hasTag(info.tags, dislikes[i]) then disposition = "dislike"; break end
        end
    end
    if disposition == "neutral" and info.tags and likes then
        for i = 1, #likes do
            if hasTag(info.tags, likes[i]) then disposition = "like"; break end
        end
    end
    if disposition == "neutral" and info.category and type(profile.preferredCategory) == "string" then
        if string.lower(tostring(info.category)) == string.lower(profile.preferredCategory) then
            disposition = "like"
        end
    end
    local mult = DISPOSITION_MULTIPLIER[disposition] or 1.0
    local valueScale = math.max(0.5, math.min(2.5, math.log(1 + info.baseValue) / 2.2))
    local baseApproval = 6 * valueScale * mult
    local baseRespect = 3 * valueScale * mult
    return {
        disposition = disposition,
        multiplier = mult,
        approvalDelta = math.floor(baseApproval + (baseApproval >= 0 and 0.5 or -0.5)),
        respectDelta = math.floor(baseRespect + (baseRespect >= 0 and 0.5 or -0.5)),
        familiarityDelta = disposition == "dislike" and 1 or 3,
        moraleDelta = disposition == "dislike" and -2 or math.max(1, math.floor(3 * valueScale)),
        item = info,
    }
end

return GiftService
