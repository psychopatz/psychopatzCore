-- Unified Core OnDeviceText Broadcast & Event NLP Digest (E7A).
-- Sole authoritative Core OnDeviceText digest & flyweight WorldKnowledge publisher.
-- Zero-alloc fast-path, PC_RingCache per-channel line buffers (MAX=16, 0 save bytes),
-- flyweight shared Facts (MAX_BROADCAST_FACTS=24, excerpt <= 72 chars), and pluggable
-- RegisterClassifier / RegisterListener. Reactions live in PsychopatzBroadcastDigest_Reactions.lua.
-- Kahlua2-safe Lua 5.1; <= 330 LOC.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local RingCache = require "PsychopatzCore/Collections/PC_RingCache"
local WorldKnowledge = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge"
local Rules = require "PsychopatzCore/WorldKnowledge/PsychopatzBroadcastDigest_Rules"
local Reactions = require "PsychopatzCore/WorldKnowledge/PsychopatzBroadcastDigest_Reactions"
local AffectScorer = require "PsychopatzCore/ConvoEngine/NLU/AffectiveFallbackScorer"

PsychopatzCore = PsychopatzCore or {}
local Digest = PsychopatzCore.BroadcastDigest or {}
PsychopatzCore.BroadcastDigest = Digest
if type(WorldKnowledge) == "table" then WorldKnowledge.BroadcastDigest = Digest end

Digest.VERSION = 1
Digest.MAX_CHANNELS = 16
Digest.BUFFER_MIN_LINES = 3
Digest.BUFFER_MAX_LINES = 6
Digest.MAX_BROADCAST_FACTS = 24
Digest.MAX_EXCERPT_LEN = 72
Digest.DEDUPE_BUCKET_HOURS = 4
Digest.FRESH_SHOCK_HOURS = 2.0

Digest._classifiers = Digest._classifiers or {}
Digest._classifierList = Digest._classifierList or {}
Digest._listeners = Digest._listeners or {}
Digest._listenerList = Digest._listenerList or {}
Digest._rawListeners = Digest._rawListeners or {}
Digest._rawListenerList = Digest._rawListenerList or {}
Digest._channelBuffers = Digest._channelBuffers or RingCache.NewMap(Digest.MAX_CHANNELS)
Digest._broadcastFactRing = Digest._broadcastFactRing or RingCache.NewList(Digest.MAX_BROADCAST_FACTS)
Digest._reactedActors = Digest._reactedActors or RingCache.NewMap(256)

local function compareByPrioThenID(a, b)
    if a.priority ~= b.priority then return a.priority < b.priority end
    return a.id < b.id
end

local function rebuildSorted(map, list)
    local n = 0
    for _, entry in pairs(map) do n = n + 1; list[n] = entry end
    for i = #list, n + 1, -1 do list[i] = nil end
    if n > 1 then PC_Util.sort(list, compareByPrioThenID) end
end

local function safeCall(obj, method, ...)
    if obj == nil or type(obj[method]) ~= "function" then return nil end
    local ok, val = pcall(obj[method], obj, ...)
    return ok and val or nil
end

local function trim(s) return (string.gsub(string.gsub(tostring(s or ""), "^%s+", ""), "%s+$", "")) end
local function slugify(s, maxLen)
    local out = string.lower(string.gsub(tostring(s or "unknown"), "[^%w]+", "_"))
    out = string.gsub(string.gsub(out, "^_+", ""), "_+$", "")
    if out == "" then out = "unknown" end
    return (#out > (maxLen or 28)) and string.sub(out, 1, maxLen or 28) or out
end

function Digest.IsStaticLine(line)
    if type(line) ~= "string" or line == "" then return true end
    if ZomboidRadio and type(ZomboidRadio.isStaticSound) == "function" then
        local ok, res = pcall(ZomboidRadio.isStaticSound, line)
        if ok and res == true then return true end
    end
    local lower = string.lower(line)
    if string.find(lower, "fzzt", 1, true) or string.find(lower, "bzzt", 1, true)
        or string.find(lower, "wzzt", 1, true) or string.find(lower, "kshh", 1, true)
    then
        if #lower < 18 then return true end
    end
    return false
end

function Digest.StripMarkup(line)
    if type(line) ~= "string" or line == "" then return "" end
    local s = string.gsub(line, "<%s*[bfw]zzt%s*>", " ")
    s = string.gsub(s, "%[[%w_]+=[^%]]*%]", " ")
    s = string.gsub(s, "<[^>]+>", " ")
    s = string.gsub(s, "[%c]+", " ")
    s = string.gsub(s, "%s+", " ")
    return trim(s)
end

local function truncateExcerpt(s)
    s = trim(s)
    if #s <= Digest.MAX_EXCERPT_LEN then return s end
    local cut = string.sub(s, 1, Digest.MAX_EXCERPT_LEN - 3)
    local sp = string.match(cut, "^(.*)%s+%S*$")
    return ((sp and #sp >= 36) and sp or cut) .. "..."
end

function Digest.RegisterClassifier(id, fn, priority)
    id = tostring(id or "")
    if id == "" or type(fn) ~= "function" then return false end
    Digest._classifiers[id] = { id = id, fn = fn, priority = tonumber(priority) or 50 }
    rebuildSorted(Digest._classifiers, Digest._classifierList)
    return true
end

function Digest.UnregisterClassifier(id)
    id = tostring(id or "")
    if not Digest._classifiers[id] then return false end
    Digest._classifiers[id] = nil
    rebuildSorted(Digest._classifiers, Digest._classifierList)
    return true
end

function Digest.RegisterListener(id, fn, priority)
    id = tostring(id or "")
    if id == "" or type(fn) ~= "function" then return false end
    Digest._listeners[id] = { id = id, fn = fn, priority = tonumber(priority) or 50 }
    rebuildSorted(Digest._listeners, Digest._listenerList)
    return true
end

function Digest.UnregisterListener(id)
    id = tostring(id or "")
    if not Digest._listeners[id] then return false end
    Digest._listeners[id] = nil
    rebuildSorted(Digest._listeners, Digest._listenerList)
    return true
end

function Digest.RegisterRawListener(id, fn, priority)
    id = tostring(id or "")
    if id == "" or type(fn) ~= "function" then return false end
    Digest._rawListeners[id] = { id = id, fn = fn, priority = tonumber(priority) or 50 }
    rebuildSorted(Digest._rawListeners, Digest._rawListenerList)
    return true
end

function Digest.UnregisterRawListener(id)
    id = tostring(id or "")
    if not Digest._rawListeners[id] then return false end
    Digest._rawListeners[id] = nil
    rebuildSorted(Digest._rawListeners, Digest._rawListenerList)
    return true
end

Digest.RegisterClassifier("core.vanilla_hidden_arcs", Rules.ClassifyVanillaHiddenArcs, 20)

local function resolveDeviceMeta(device, opts)
    local dd = device and safeCall(device, "getDeviceData") or nil
    local isTV = (opts.isTV == true) or (dd and safeCall(dd, "getIsTelevision") == true)
        or (type(instanceof) == "function" and device and instanceof(device, "IsoTelevision") == true)
        or (type(device) == "table" and device.isTelevision == true)
    local freq = tonumber(opts.frequency) or (dd and tonumber(safeCall(dd, "getChannel"))) or nil
    local isEmergency = (opts.isEmergency == true) or (dd and safeCall(dd, "isEmergencyBroadcast") == true)
        or (type(device) == "table" and device.isEmergencyBroadcast == true)
    local chName = opts.channelName or (type(device) == "table" and device.channelName) or nil
    if (not chName or chName == "") and freq ~= nil and ZomboidRadio and type(ZomboidRadio.getInstance) == "function" then
        local radio = ZomboidRadio.getInstance()
        chName = radio and safeCall(radio, "getChannelName", freq) or nil
    end
    if (not chName or chName == "") and freq ~= nil then
        chName = Rules.NEWS_CHANNELS[freq] or Rules.SKILL_CHANNELS[freq] or Rules.MILITARY_CHANNELS[freq]
            or Rules.SURVIVOR_CHANNELS[freq] or Rules.MUSIC_CHANNELS[freq] or Rules.ENTERTAINMENT_CHANNELS[freq]
    end
    if (not chName or chName == "") and isEmergency then chName = "Automated Emergency Broadcast" end
    local media = dd and safeCall(dd, "getMediaData") or nil
    local mTitle = media and (safeCall(media, "getTitleEN") or safeCall(media, "getTitle"))
    local mSub = media and (safeCall(media, "getSubtitleEN") or safeCall(media, "getSubtitle"))
    local mCat = media and safeCall(media, "getCategory")
    local catLow = string.lower(tostring(mCat or ""))
    local mKind = (catLow == "home-vhs" and "home_vhs") or (catLow == "retail-vhs" and "vhs")
        or (catLow == "cds" and "cd") or (isTV and "tv" or "radio")
    return dd, isTV, freq, isEmergency, chName, mTitle, mSub, mCat, mKind
end

function Digest.Classify(guid, codes, line, device, opts)
    opts = type(opts) == "table" and opts or {}
    if Digest.IsStaticLine(line) then return { isStatic = true } end
    local cleanText = Digest.StripMarkup(line)
    if #cleanText < 4 then return { isStatic = true } end

    local dd, isTV, freq, isEmergency, chName, mediaTitle, mediaSubtitle, mediaCategory, mediaKind = resolveDeviceMeta(device, opts)
    local lowerLine, lowerCh = string.lower(cleanText), string.lower(tostring(chName or ""))
    local lowerAll = lowerLine .. " " .. lowerCh .. " " .. string.lower(tostring(mediaTitle or ""))
    local skillLabel = Rules.DetectSkillCode(codes)
    local episode = Rules.DetectEpisode(lowerAll, mediaTitle, mediaSubtitle)
    local place = Rules.DetectPlace(lowerLine)
    local scored = AffectScorer and type(AffectScorer.ScoreBroadcast) == "function" and AffectScorer.ScoreBroadcast(cleanText) or nil

    local customCtx = {
        guid = guid, codes = codes, line = cleanText, rawLine = line, device = device,
        deviceData = dd, frequency = freq, channelName = chName, mediaKind = mediaKind,
        mediaTitle = mediaTitle, mediaSubtitle = mediaSubtitle, mediaCategory = mediaCategory,
        isEmergency = isEmergency, isTV = isTV, place = place, scored = scored,
    }
    for i = 1, #Digest._classifierList do
        local c = Digest._classifierList[i]
        local ok, res = PC_Util.safeBoundary("BroadcastDigest.Classifier:" .. c.id, c.fn, customCtx)
        if ok and type(res) == "table" and res.theme then
            local prof = WorldKnowledge.ResolveEventProfile(res.theme, cleanText)
            res.isStatic, res.place, res.cleanLine = false, res.place or place, cleanText
            res.excerpt = res.excerpt or truncateExcerpt(cleanText)
            res.claim = res.claim or res.topicLabel or res.episode or res.excerpt
            res.channel = res.channel or res.channelName or chName or "the broadcast"
            res.channelName = res.channelName or res.channel
            res.show = res.show or res.showName or res.channel
            res.showName = res.showName or res.show
            res.valence = tonumber(res.valence) or (scored and scored.valence) or prof.valence
            res.arousal = tonumber(res.arousal) or (scored and scored.arousal) or nil
            res.dominance = tonumber(res.dominance) or (scored and scored.dominance) or nil
            res.vadQuadrant = res.vadQuadrant or (scored and scored.vadQuadrant) or nil
            res.emotion = res.emotion or (scored and scored.emotion) or prof.emotion
            return res
        end
    end

    local theme, storyTopic, directorPolicy, urgency, tier, topicLabel
    theme, storyTopic, directorPolicy, urgency, tier, topicLabel, episode = Rules.ClassifyBuiltinTheme(
        { freq = freq, isTV = isTV, isEmergency = isEmergency, chName = chName, mediaKind = mediaKind },
        lowerLine, lowerCh, lowerAll, skillLabel, episode, place,
        WorldKnowledge.ResolveEventProfile, cleanText
    )

    local showName = (type(mediaTitle) == "string" and mediaTitle ~= "" and mediaTitle)
        or (type(episode) == "string" and episode ~= "" and episode)
        or (type(chName) == "string" and chName ~= "" and chName) or "the broadcast"
    local prof = WorldKnowledge.ResolveEventProfile(theme, cleanText)
    local valence = (scored and scored.valence ~= nil) and scored.valence or prof.valence
    local emotion = (scored and scored.emotion) or prof.emotion
    local excerpt = truncateExcerpt(cleanText)
    local claim = (place and topicLabel and string.find(string.lower(topicLabel), string.lower(place), 1, true) == nil)
        and (topicLabel .. " near " .. place) or (topicLabel or excerpt)

    return {
        isStatic = false, theme = theme, mediaKind = mediaKind,
        channel = chName or showName, channelName = chName or showName,
        show = showName, showName = showName, episode = episode or showName,
        topicLabel = topicLabel or showName, place = place, claim = claim,
        excerpt = excerpt, valence = valence, emotion = emotion,
        arousal = scored and scored.arousal or nil,
        dominance = scored and scored.dominance or nil,
        vadQuadrant = scored and scored.vadQuadrant or nil,
        padDelta = scored and scored.padDelta or nil,
        storyTopic = storyTopic, directorPolicy = directorPolicy,
        urgency = urgency, tier = tier, frequency = freq,
        skillLabel = skillLabel, isEmergency = isEmergency == true,
        isTV = isTV == true, cleanLine = cleanText,
    }
end

local function shouldDigestImmediately(info, lineCount, opts)
    if opts.immediate == true then return true end
    if lineCount >= Digest.BUFFER_MIN_LINES then return true end
    if info.isEmergency == true or (tonumber(info.tier) or 1) >= 2 then return true end
    if info.place ~= nil and math.abs(tonumber(info.valence) or 0) >= 0.30 then return true end
    return false
end

function Digest.Ingest(guid, codes, x, y, z, line, device, opts)
    opts = type(opts) == "table" and opts or {}
    if Digest.IsStaticLine(line) then return nil, "static_line" end
    local cleanLine = Digest.StripMarkup(line)
    if #cleanLine < 4 then return nil, "empty_after_strip" end

    local nowHours = tonumber(opts.worldAgeHours or opts.nowHours)
        or (PsychopatzCore.EngineSignals and PsychopatzCore.EngineSignals.GetWorldAgeHours and PsychopatzCore.EngineSignals.GetWorldAgeHours()) or 0

    for i = 1, #Digest._rawListenerList do
        local l = Digest._rawListenerList[i]
        PC_Util.safeBoundary("BroadcastDigest.RawListener:" .. l.id, l.fn, guid, codes, x, y, z, cleanLine, device, nowHours, opts)
    end

    local info = Digest.Classify(guid, codes, cleanLine, device, opts)
    if not info or info.isStatic == true then return nil, "static_classified" end

    local chKey = slugify(info.channelName or guid or "broadcast", 32)
    local buf = Digest._channelBuffers:Get(chKey)
    if not buf then
        buf = { lines = RingCache.NewList(Digest.BUFFER_MAX_LINES), lastAt = nowHours }
        Digest._channelBuffers:Put(chKey, buf)
    end
    buf.lines:Push(cleanLine)
    buf.lastAt = nowHours
    if not shouldDigestImmediately(info, buf.lines:Len(), opts) then
        return { buffered = true, channel = info.channelName, bufferedCount = buf.lines:Len(), info = info }, "buffered"
    end

    local bucket = math.floor(nowHours / Digest.DEDUPE_BUCKET_HOURS)
    local factID = "fact:core:broadcast:" .. chKey .. ":" .. slugify(info.theme, 24) .. ":" .. tostring(bucket)
    local prof = WorldKnowledge.ResolveEventProfile(info.theme, cleanLine)
    local ttl = math.max(24, math.min(48, tonumber(prof.ttlHours) or (info.tier >= 2 and 48 or 24)))
    local fact, status = WorldKnowledge.Publish({
        factID = factID, kind = "media.broadcast", producer = "core:broadcast_digest",
        provenance = "radio", retention = "historical", isBroadcast = true,
        occurredAt = nowHours, observedAt = nowHours, expiresAt = nowHours + ttl,
        severity = math.max(0.2, math.min(1.0, math.abs(tonumber(info.valence) or 0.45))),
        confidence = 0.85, shareable = true,
        subject = { id = "radio:" .. chKey, kind = "broadcast", name = info.channelName },
        location = info.place and { id = "place:" .. slugify(info.place, 24), kind = "region", name = info.place } or nil,
        payload = {
            channel = info.channelName, show = info.showName, theme = info.theme,
            place = info.place, claim = info.claim, excerpt = info.excerpt,
            valence = info.valence, emotion = info.emotion, mediaKind = info.mediaKind,
            storyTopic = info.storyTopic,
        },
    }, { now = nowHours })

    if fact then
        if status == "added" then
            local evictedID = Digest._broadcastFactRing:Push(fact.factID)
            if evictedID and evictedID ~= fact.factID and WorldKnowledge.LedgerState and WorldKnowledge.LedgerState.facts then
                local oldF = WorldKnowledge.LedgerState.facts[evictedID]
                if type(oldF) == "table" then oldF.expiresAt = nowHours end
            end
        end
        info.factID, info.fact, info.worldAgeHours = fact.factID, fact, nowHours
        info.x, info.y, info.z, info.device, info.codes, info.guid = x, y, z, device, codes, guid

        if type(opts.listeners) == "table" then
            for i = 1, #opts.listeners do
                Digest.ApplyListeningReaction(opts.listeners[i], info, { worldAgeHours = nowHours })
            end
        end
        for i = 1, #Digest._listenerList do
            local l = Digest._listenerList[i]
            PC_Util.safeBoundary("BroadcastDigest.Listener:" .. l.id, l.fn, info, fact, opts)
        end
    end
    return info, status or "digested"
end

function Digest.Reset()
    Digest._channelBuffers:Clear()
    Digest._broadcastFactRing:Clear()
    Digest._reactedActors:Clear()
    if type(WorldKnowledge) == "table" then WorldKnowledge.lastBroadcastFactID = nil end
    return true
end

Reactions.attach(Digest)

return Digest
