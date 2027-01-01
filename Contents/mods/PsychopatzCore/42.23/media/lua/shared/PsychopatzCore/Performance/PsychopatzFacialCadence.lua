-- Pure-Lua emotive word-by-word lip-sync & reflex cadence engine.
-- Shared identically by Portraits, Live 3D World NPCs, Local Player, and TextReveal.
-- Zero engine calls, zero bare table.sort, zero hot-path closures, Kahlua2-safe Lua 5.1.

local Catalog = require "PsychopatzCore/Performance/PsychopatzFacialCatalog"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Performance = rawget(PsychopatzCore, "Performance") or {}
PsychopatzCore.Performance.Facial = rawget(PsychopatzCore.Performance, "Facial") or {}

local Facial = PsychopatzCore.Performance.Facial
local Cadence = Facial.Cadence or {}
Facial.Cadence = Cadence

Cadence.VERSION = 1
Cadence.DEFAULT_WORDS_PER_SEC = 15

local function countSyllables(core)
    local count = 0
    local inVowel = false
    for i = 1, #core do
        local c = string.sub(core, i, i)
        local isV = (c == "a" or c == "e" or c == "i" or c == "o" or c == "u" or c == "y"
            or c == "A" or c == "E" or c == "I" or c == "O" or c == "U" or c == "Y")
        if isV and not inVowel then
            count = count + 1
            inVowel = true
        elseif not isV then
            inVowel = false
        end
    end
    if count < 1 then return 1 end
    if count > 3 then return 3 end
    return count
end

local function hasOpenVowel(core)
    return string.find(core, "[aouAOU]") ~= nil
end

local function trailingPauseMs(word, baseWordMs)
    local len = #word
    if len == 0 then return 0 end
    if len >= 3 and string.sub(word, len - 2, len) == "..." then
        return math.max(240, baseWordMs * 2.8)
    end
    local last = string.sub(word, len, len)
    if last == "." or last == "!" or last == "?" then
        return math.max(210, baseWordMs * 2.4)
    end
    if last == "," or last == ";" or last == ":" then
        return math.max(120, baseWordMs * 1.45)
    end
    return 0
end

local function splitStageSegments(text)
    local segments = {}
    local raw = tostring(text or "")
    local len = #raw
    local pos = 1
    while pos <= len do
        local s = string.find(raw, "*", pos, true)
        if not s then
            segments[#segments + 1] = { text = string.sub(raw, pos), stage = false }
            break
        end
        -- Ignore Markdown bold "**"
        if string.sub(raw, s, s + 1) == "**" then
            local nextBold = string.find(raw, "**", s + 2, true)
            if nextBold then
                segments[#segments + 1] = { text = string.sub(raw, pos, nextBold + 1), stage = false }
                pos = nextBold + 2
            else
                segments[#segments + 1] = { text = string.sub(raw, pos), stage = false }
                break
            end
        else
            local e = string.find(raw, "*", s + 1, true)
            if e and e > s + 1 then
                if s > pos then
                    segments[#segments + 1] = { text = string.sub(raw, pos, s - 1), stage = false }
                end
                segments[#segments + 1] = { text = string.sub(raw, s, e), stage = true }
                pos = e + 1
            else
                segments[#segments + 1] = { text = string.sub(raw, pos), stage = false }
                break
            end
        end
    end
    return segments
end

-- Build a deterministic word-by-word emotive speech schedule.
-- opts = { feeling = "calm", intensity = "moderate", wordsPerSec = 15 }
function Cadence.BuildSpeechSchedule(text, opts)
    opts = type(opts) == "table" and opts or {}
    local wps = tonumber(opts.wordsPerSec) or Cadence.DEFAULT_WORDS_PER_SEC
    if wps < 4 then wps = 4 end
    if wps > 40 then wps = 40 end
    local baseWordMs = 1000 / wps

    local fSpec = Catalog.GetFeeling(opts.feeling or opts.feelingFamily)
    local intensity = string.lower(tostring(opts.intensity or "moderate"))
    local restMouth = fSpec.restingMouth or "neutral"
    local halfMouth = fSpec.speakHalf or "talk_half"
    local wideMouth = (intensity == "strong") and (fSpec.strongWide or fSpec.speakWide) or (fSpec.speakWide or "talk_wide")
    local strongWide = fSpec.strongWide or wideMouth

    local tokens = {}
    local tMs = 0
    local segments = splitStageSegments(text)

    for segIdx = 1, #segments do
        local seg = segments[segIdx]
        local isStage = seg.stage == true
        for word in string.gmatch(seg.text, "%S+") do
            local core = string.gsub(word, "[^%w']", "")
            local lenFactor = 0.65 + (#core * 0.11)
            if lenFactor < 0.75 then lenFactor = 0.75 end
            if lenFactor > 1.85 then lenFactor = 1.85 end
            local wordMs = baseWordMs * lenFactor
            local pauseMs = trailingPauseMs(word, baseWordMs)

            local beats = {}
            if isStage or #core == 0 then
                beats[1] = { tMs = tMs, mouth = restMouth }
            else
                local syllables = countSyllables(core)
                local lastChar = string.sub(word, #word, #word)
                local isExclaim = (lastChar == "!")
                local widePrimary = hasOpenVowel(core) or isExclaim
                local emWide = isExclaim and strongWide or wideMouth
                local slotMs = wordMs / syllables
                for s = 0, syllables - 1 do
                    local shape
                    if s == 0 then
                        shape = widePrimary and emWide or halfMouth
                    elseif s == 1 then
                        shape = widePrimary and halfMouth or emWide
                    else
                        shape = halfMouth
                    end
                    beats[#beats + 1] = { tMs = tMs + (s * slotMs), mouth = shape }
                end
                if pauseMs > 0 then
                    beats[#beats + 1] = { tMs = tMs + wordMs, mouth = restMouth }
                end
            end

            tokens[#tokens + 1] = {
                text = word,
                stage = isStage,
                startMs = tMs,
                speakEndMs = tMs + wordMs,
                endMs = tMs + wordMs + pauseMs,
                pauseMs = pauseMs,
                beats = beats,
            }
            tMs = tMs + wordMs + pauseMs
        end
    end

    return {
        text = tostring(text or ""),
        feeling = fSpec.id,
        intensity = intensity,
        upper = fSpec.upper,
        restingMouth = restMouth,
        wordsPerSec = wps,
        totalDurationMs = tMs,
        tokens = tokens,
    }
end

-- Sample mouth shape & revealed word count at elapsedMs (zero allocations).
-- Returns: mouth, visibleCount, isSpeaking, isStage, isDone
function Cadence.SampleSpeech(schedule, elapsedMs)
    if type(schedule) ~= "table" then
        return "neutral", 0, false, false, true
    end
    local rest = schedule.restingMouth or "neutral"
    local tokens = schedule.tokens
    if type(tokens) ~= "table" or #tokens == 0 then
        return rest, 0, false, false, true
    end
    local t = tonumber(elapsedMs) or 0
    if t >= (schedule.totalDurationMs or 0) then
        return rest, #tokens, false, false, true
    end
    if t < 0 then t = 0 end

    local visibleCount = 0
    local activeToken = nil
    for i = 1, #tokens do
        local tok = tokens[i]
        if t >= tok.startMs then
            visibleCount = i
            if t < tok.endMs then
                activeToken = tok
            end
        else
            break
        end
    end

    if not activeToken then
        return rest, visibleCount, true, false, false
    end

    local mouth = rest
    local beats = activeToken.beats
    if type(beats) == "table" then
        for b = 1, #beats do
            if t >= beats[b].tMs then
                mouth = beats[b].mouth
            else
                break
            end
        end
    end

    return mouth, visibleCount, true, activeToken.stage == true, false
end

-- Compute total non-sustained duration of a reflex sequence.
function Cadence.ReflexDurationMs(reflex)
    if type(reflex) ~= "table" or type(reflex.beats) ~= "table" then return 0 end
    local total = 0
    for i = 1, #reflex.beats do
        total = total + (tonumber(reflex.beats[i].durMs) or 0)
    end
    return total
end

-- Sample a multi-beat reflex sequence at elapsedMs (zero allocations).
-- Returns: upper, blink, mouth, isDone
function Cadence.SampleReflex(reflex, elapsedMs)
    if type(reflex) ~= "table" or type(reflex.beats) ~= "table" or #reflex.beats == 0 then
        return nil, nil, nil, true
    end
    local beats = reflex.beats
    if reflex.sustained == true then
        local b1 = beats[1]
        return b1.upper, b1.blink, b1.mouth, false
    end
    local t = math.max(0, tonumber(elapsedMs) or 0)
    local acc = 0
    for i = 1, #beats do
        local b = beats[i]
        acc = acc + (tonumber(b.durMs) or 0)
        if t < acc then
            return b.upper, b.blink, b.mouth, false
        end
    end
    local last = beats[#beats]
    return last.upper, last.blink, last.mouth, true
end

return Cadence
