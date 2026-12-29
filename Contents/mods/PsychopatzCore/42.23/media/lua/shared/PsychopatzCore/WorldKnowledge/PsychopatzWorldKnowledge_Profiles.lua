-- Pluggable World-Event Reaction Profiles & Spatial POI Fact Helpers for WorldKnowledge.
-- Cohesive <= 250 LOC slice loaded by PsychopatzWorldKnowledge.lua (E7A).
-- Supports RegisterEventProfile(id, spec) plus automatic ScoreBroadcast fallback
-- for unknown future vanilla/modded TV/radio/world events.
-- Kahlua2-safe Lua 5.1; zero bare table.sort, zero hot-path closures.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

local ProfilesSlice = {}

local _affectScorer = nil
local function getAffectScorer()
    if _affectScorer ~= nil then return _affectScorer or nil end
    local mod = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.NLU
        and PsychopatzCore.ConvoEngine.NLU.AffectiveFallbackScorer or nil
    if not mod then
        local ok, loaded = pcall(require, "PsychopatzCore/ConvoEngine/NLU/AffectiveFallbackScorer")
        mod = (ok and type(loaded) == "table") and loaded or false
    end
    _affectScorer = mod
    return mod or nil
end

local BUILTIN_PROFILES = {
    news_outbreak = {
        label = "outbreak news", valence = -0.70, emotion = "fear",
        baseDV = -22, baseDA = 28, baseDD = -16, braveDD = 18,
        ttlHours = 48, tier = 2, urgency = 56, storyTopic = "post_news",
        directorPolicy = "broadcast_news", tags = { "outbreak", "news", "crisis" },
    },
    news_general = {
        label = "news broadcast", valence = -0.25, emotion = "suspicious",
        baseDV = -10, baseDA = 12, baseDD = -4, braveDD = 6,
        ttlHours = 24, tier = 1, urgency = 34, storyTopic = "post_news",
        directorPolicy = "broadcast_news", tags = { "news" },
    },
    aebs_air_activity = {
        label = "air activity alert", valence = -0.80, emotion = "fear",
        baseDV = -26, baseDA = 34, baseDD = -22, braveDD = 16,
        ttlHours = 48, tier = 3, urgency = 86, storyTopic = "post_aebs_alert",
        directorPolicy = "broadcast_aebs_urgent", tags = { "aebs", "helicopter", "crisis" },
    },
    aebs_power_warning = {
        label = "power grid warning", valence = -0.65, emotion = "despair",
        baseDV = -20, baseDA = 24, baseDD = -14, braveDD = 10,
        ttlHours = 48, tier = 3, urgency = 84, storyTopic = "post_aebs_alert",
        directorPolicy = "broadcast_aebs_urgent", tags = { "aebs", "utilities", "crisis" },
    },
    aebs_weather_warning = {
        label = "emergency weather forecast", valence = -0.40, emotion = "fear",
        baseDV = -14, baseDA = 16, baseDD = -8, braveDD = 8,
        ttlHours = 24, tier = 2, urgency = 54, storyTopic = "post_aebs_alert",
        directorPolicy = "broadcast_news", tags = { "aebs", "weather" },
    },
    military_comms = {
        label = "military radio chatter", valence = -0.65, emotion = "fear",
        baseDV = -20, baseDA = 26, baseDD = -14, braveDD = 18,
        ttlHours = 48, tier = 2, urgency = 54, storyTopic = "post_military_radio",
        directorPolicy = "broadcast_news", tags = { "military", "crisis" },
    },
    survivor_radio = {
        label = "survivor distress call", valence = -0.50, emotion = "grief",
        baseDV = -16, baseDA = 20, baseDD = -10, braveDD = 12,
        ttlHours = 36, tier = 2, urgency = 48, storyTopic = "post_survivor_radio",
        directorPolicy = "broadcast_news", tags = { "survivor", "radio" },
    },
    numbers_station = {
        label = "numbers station broadcast", valence = -0.45, emotion = "suspicious",
        baseDV = -14, baseDA = 18, baseDD = -10, braveDD = 10,
        ttlHours = 48, tier = 2, urgency = 50, storyTopic = "post_numbers_station",
        directorPolicy = "broadcast_news", tags = { "military", "mystery" },
    },
    cannibal_radio = {
        label = "cannibal broadcast", valence = -0.90, emotion = "disgust",
        baseDV = -28, baseDA = 32, baseDD = -20, braveDD = 20,
        ttlHours = 48, tier = 2, urgency = 58, storyTopic = "post_cannibal_radio",
        directorPolicy = "broadcast_news", tags = { "threat", "crisis", "hostile" },
    },
    pastor_radio = {
        label = "doomsday sermon", valence = -0.35, emotion = "sad",
        baseDV = -12, baseDA = 12, baseDD = -8, braveDD = 4,
        ttlHours = 36, tier = 1, urgency = 42, storyTopic = "post_pastor_radio",
        directorPolicy = "broadcast_news", tags = { "radio", "morale" },
    },
    skill_show = {
        label = "instructional broadcast", valence = 0.45, emotion = "warmth",
        baseDV = 12, baseDA = 4, baseDD = 6, braveDD = 6,
        ttlHours = 24, tier = 1, urgency = 34, storyTopic = "post_skill_show",
        directorPolicy = "broadcast_ambient", tags = { "skill", "positive" },
    },
    music_radio = {
        label = "music broadcast", valence = 0.50, emotion = "warmth",
        baseDV = 14, baseDA = 4, baseDD = 4, braveDD = 4,
        ttlHours = 24, tier = 1, urgency = 26, storyTopic = "post_entertainment",
        directorPolicy = "broadcast_ambient", tags = { "music", "positive" },
    },
    entertainment_tv = {
        label = "television show", valence = 0.30, emotion = "relief",
        baseDV = 8, baseDA = 2, baseDD = 2, braveDD = 2,
        ttlHours = 24, tier = 1, urgency = 26, storyTopic = "post_entertainment",
        directorPolicy = "broadcast_ambient", tags = { "entertainment", "positive" },
    },
    home_vhs = {
        label = "home video tape", valence = -0.15, emotion = "sad",
        baseDV = -6, baseDA = 4, baseDD = -4, braveDD = 2,
        ttlHours = 24, tier = 1, urgency = 32, storyTopic = "post_home_vhs",
        directorPolicy = "broadcast_ambient", tags = { "vhs", "nostalgia" },
    },
}

local function cleanPoiLocation(rawLoc)
    local locLabel = tostring(rawLoc or "")
    locLabel = string.gsub(locLabel, "^%s+", "")
    locLabel = string.gsub(locLabel, "%s+$", "")
    if locLabel == "" then return nil, nil end
    local cleanLoc = locLabel
    local lowerLoc = string.lower(cleanLoc)
    local prefixes = { "inside ", "in ", "outside ", "near ", "by ", "at ", "on " }
    for i = 1, #prefixes do
        local p = prefixes[i]
        if string.sub(lowerLoc, 1, #p) == p then
            cleanLoc = string.sub(cleanLoc, #p + 1)
            break
        end
    end
    local slug = string.lower(string.gsub(cleanLoc, "[^%w]+", "_"))
    slug = string.gsub(slug, "^_+", "")
    slug = string.gsub(slug, "_+$", "")
    if slug == "" then slug = "area" end
    if #slug > 40 then slug = string.sub(slug, 1, 40) end
    return cleanLoc, slug
end

function ProfilesSlice.attach(WKG, currentWorldAgeHours)
    WKG._eventProfiles = WKG._eventProfiles or {}

    function WKG.RegisterEventProfile(id, spec)
        local key = string.lower(tostring(id or ""))
        if key == "" or type(spec) ~= "table" then return false, "event_profile_invalid" end
        local entry = {
            id = key,
            label = tostring(spec.label or key),
            valence = tonumber(spec.valence) or 0,
            emotion = tostring(spec.emotion or "calm"),
            baseDV = tonumber(spec.baseDV) or 0,
            baseDA = tonumber(spec.baseDA) or 0,
            baseDD = tonumber(spec.baseDD) or 0,
            braveDD = tonumber(spec.braveDD) or (tonumber(spec.baseDD) or 0),
            ttlHours = math.max(1, tonumber(spec.ttlHours) or 24),
            tier = tonumber(spec.tier) or 1,
            urgency = tonumber(spec.urgency) or 32,
            storyTopic = spec.storyTopic,
            directorPolicy = spec.directorPolicy or "broadcast_ambient",
            tags = type(spec.tags) == "table" and spec.tags or {},
        }
        WKG._eventProfiles[key] = entry
        return true, entry
    end

    function WKG.GetEventProfile(id)
        local key = string.lower(tostring(id or ""))
        return key ~= "" and WKG._eventProfiles[key] or nil
    end

    function WKG.ListEventProfiles()
        local out = {}
        for _, entry in pairs(WKG._eventProfiles) do
            out[#out + 1] = entry
        end
        if #out > 1 then PC_Util.sort(out, PC_Util.compareIdAsc) end
        return out
    end

    -- Resolves a registered profile OR derives an automatic fallback profile for
    -- unknown future vanilla/modded events via AffectiveFallbackScorer.ScoreBroadcast.
    function WKG.ResolveEventProfile(id, textOrOpts)
        local key = string.lower(tostring(id or ""))
        local exact = key ~= "" and WKG._eventProfiles[key] or nil
        if exact then return exact, "registered" end

        local text = type(textOrOpts) == "string" and textOrOpts
            or (type(textOrOpts) == "table" and (textOrOpts.text or textOrOpts.excerpt or textOrOpts.claim)) or ""
        local scorer = getAffectScorer()
        local scored = (scorer and type(scorer.ScoreBroadcast) == "function" and text ~= "")
            and scorer.ScoreBroadcast(text) or nil
        local val = (scored and tonumber(scored.valence)) or (type(textOrOpts) == "table" and tonumber(textOrOpts.valence)) or 0
        local emo = (scored and scored.emotion) or (type(textOrOpts) == "table" and textOrOpts.emotion) or "calm"

        local baseDV = math.floor(val * 28 + (val >= 0 and 0.5 or -0.5))
        local baseDA = (val < -0.15) and math.floor(math.abs(val) * 32 + 6) or ((val > 0.15) and 6 or 4)
        local baseDD = (val < -0.15) and math.floor(val * 22) or 4
        local braveDD = (val < -0.15) and math.floor(math.abs(val) * 18) or 4
        return {
            id = key ~= "" and key or "unknown_event",
            label = "broadcast report",
            valence = val,
            emotion = emo,
            baseDV = baseDV,
            baseDA = baseDA,
            baseDD = baseDD,
            braveDD = braveDD,
            ttlHours = (val <= -0.45) and 36 or 24,
            tier = (val <= -0.50) and 2 or 1,
            urgency = (val <= -0.50) and 48 or 30,
            storyTopic = "post_news",
            directorPolicy = (val <= -0.35) and "broadcast_news" or "broadcast_ambient",
            tags = { "dynamic_fallback" },
            isFallback = true,
        }, "fallback_scored"
    end

    for k, v in pairs(BUILTIN_PROFILES) do
        if WKG._eventProfiles[k] == nil then
            WKG.RegisterEventProfile(k, v)
        end
    end

    function WKG.RecordSpatialHordeIntel(spec)
        if type(spec) ~= "table" then return nil, "invalid_spec" end
        local cleanLoc, slug = cleanPoiLocation(spec.locationLabel or spec.location)
        if not cleanLoc then return nil, "location_required" end
        local count = math.max(1, math.floor(tonumber(spec.count) or 12))
        local nowH = tonumber(spec.worldAgeHours) or currentWorldAgeHours() or 0
        local ttlH = math.max(1, tonumber(spec.ttlHours) or 12)
        local factID = "fact:spatial_horde:" .. slug
        local detail = "Word is there are at least " .. tostring(count)
            .. " deadheads packed around " .. cleanLoc .. ". Steer clear unless you're loaded for bear."
        return WKG.Publish({
            factID = factID, kind = "spatial_horde_spotted",
            producer = tostring(spec.producer or "spatial_callout"),
            provenance = tostring(spec.provenance or "witnessed"),
            retention = "ephemeral", occurredAt = nowH, observedAt = nowH,
            expiresAt = nowH + ttlH, severity = count >= 18 and 0.92 or 0.82,
            subject = { id = "horde_" .. slug, kind = "horde", name = "a massive horde" },
            location = { id = "loc_" .. slug, kind = "poi", name = cleanLoc },
            payload = {
                subjectLabel = "a massive horde", locationLabel = cleanLoc,
                timeLabel = "earlier today", detail = detail, count = count,
            },
        }, { now = nowH })
    end

    function WKG.RecordSpatialPoiCleared(spec)
        if type(spec) ~= "table" then return nil, "invalid_spec" end
        local cleanLoc, slug = cleanPoiLocation(spec.locationLabel or spec.location)
        if not cleanLoc then return nil, "location_required" end
        local nowH = tonumber(spec.worldAgeHours) or currentWorldAgeHours() or 0
        local ttlH = math.max(1, tonumber(spec.ttlHours) or 24)
        local staleHordeID = "fact:spatial_horde:" .. slug
        local stale = WKG.LedgerState and WKG.LedgerState.facts and WKG.LedgerState.facts[staleHordeID]
        if type(stale) == "table" then stale.expiresAt = nowH end
        local factID = "fact:spatial_poi_cleared:" .. slug
        local detail = "Folks already swept through " .. cleanLoc .. " and cleared the dead out - probably picked pretty clean by now."
        return WKG.Publish({
            factID = factID, kind = "spatial_poi_cleared",
            producer = tostring(spec.producer or "spatial_callout"),
            provenance = tostring(spec.provenance or "witnessed"),
            retention = "ephemeral", occurredAt = nowH, observedAt = nowH,
            expiresAt = nowH + ttlH, severity = 0.72,
            subject = { id = "cleared_" .. slug, kind = "area_status", name = "someone clearing out " .. cleanLoc },
            location = { id = "loc_" .. slug, kind = "poi", name = cleanLoc },
            payload = {
                subjectLabel = "someone clearing out " .. cleanLoc, locationLabel = cleanLoc,
                timeLabel = "earlier today", detail = detail,
            },
        }, { now = nowH })
    end
end

return ProfilesSlice
