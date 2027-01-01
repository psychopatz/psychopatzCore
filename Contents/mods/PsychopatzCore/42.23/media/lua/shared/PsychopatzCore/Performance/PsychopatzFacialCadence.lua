-- Pure-Lua 7-viseme emotive lip-sync, *stage direction* reflex, and activity cadence engine.
-- Shared identically by Portraits, Live 3D World NPCs, Local Player, and TextReveal.
-- Zero engine calls, zero bare table.sort, zero hot-path closures, Kahlua2-safe Lua 5.1.

local Catalog = require "PsychopatzCore/Performance/PsychopatzFacialCatalog"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Performance = rawget(PsychopatzCore, "Performance") or {}
PsychopatzCore.Performance.Facial = rawget(PsychopatzCore.Performance, "Facial") or {}

local Facial = PsychopatzCore.Performance.Facial
local Cadence = Facial.Cadence or {}
Facial.Cadence = Cadence

Cadence.VERSION = 2
Cadence.DEFAULT_WORDS_PER_SEC = 15
Cadence.MIN_VISEME_DWELL_MS = 75

local VOWEL_SHAPES = {
    vis_o = true,
    vis_e = true,
    talk_wide = true,
    smile_open = true,
    frown_open = true,
    shout = true,
    gasp = true,
    gag = true,
    grit_open = true,
}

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

-- Extract 1..3 readable grapheme-to-viseme mouth shapes with emotive vowel tinting.
local function extractWordVisemes(core, isExclaim, fSpec, intensity)
    local low = string.lower(core)
    local n = #low
    if n == 0 then return { fSpec.restingMouth or "neutral" } end

    local halfMouth = fSpec.speakHalf or "talk_half"
    local wideMouth = (intensity == "strong" or isExclaim)
        and (fSpec.strongWide or fSpec.speakWide or "talk_wide")
        or (fSpec.speakWide or "talk_wide")
    local fid = fSpec.id or "calm"
    local fam = fSpec.family or "baseline"

    local eShape = "vis_e"
    if fid == "angry" or fid == "annoyed" or fid == "disgust" then
        eShape = "grit_open"
    elseif fam == "positive" and intensity == "strong" then
        eShape = "smile_open"
    end
    local aShape = wideMouth
    local oShape = (fid == "afraid" and intensity == "strong") and "gasp" or "vis_o"

    local raw = {}
    local rawCount = 0
    local i = 1
    while i <= n do
        local ch = string.sub(low, i, i)
        local dig = (i < n) and string.sub(low, i, i + 1) or ""
        local v = nil
        local step = 1
        if dig == "ph" then
            v = "vis_fv"
            step = 2
        elseif dig == "oo" or dig == "ou" or dig == "ow" then
            v = oShape
            step = 2
        elseif dig == "ee" or dig == "ea" or dig == "ie" or dig == "ei" then
            v = eShape
            step = 2
        elseif dig == "th" or dig == "sh" or dig == "ch" then
            v = halfMouth
            step = 2
        elseif ch == "m" or ch == "b" or ch == "p" then
            v = "vis_m"
        elseif ch == "f" or ch == "v" then
            v = "vis_fv"
        elseif ch == "o" or ch == "u" or ch == "w" then
            v = oShape
        elseif ch == "e" or ch == "i" or ch == "y" then
            if ch == "e" and i == n and n > 2 then
                v = nil
            else
                v = eShape
            end
        elseif ch == "a" then
            v = aShape
        else
            v = halfMouth
        end
        if v and (rawCount == 0 or raw[rawCount] ~= v) then
            rawCount = rawCount + 1
            raw[rawCount] = v
        end
        i = i + step
    end

    if rawCount == 0 then return { halfMouth } end
    if rawCount <= 3 then return raw end

    local mid = raw[math.floor((rawCount + 1) / 2)]
    for k = 2, rawCount - 1 do
        if VOWEL_SHAPES[raw[k]] then
            mid = raw[k]
            break
        end
    end
    local picked = { raw[1] }
    if mid ~= picked[#picked] then
        picked[#picked + 1] = mid
    end
    if raw[rawCount] ~= picked[#picked] then
        picked[#picked + 1] = raw[rawCount]
    end
    return picked
end

-- Build a deterministic word-by-word 7-viseme emotive speech schedule.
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

    local tokens = {}
    local tMs = 0
    local segments = splitStageSegments(text)

    for segIdx = 1, #segments do
        local seg = segments[segIdx]
        local isStage = seg.stage == true
        local segReflex = isStage and Catalog.ResolveReflexForStageDirection(seg.text) or nil
        local firstInStage = true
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
                local lastChar = string.sub(word, #word, #word)
                local visemes = extractWordVisemes(core, lastChar == "!", fSpec, intensity)
                local maxSlots
                if #core <= 2 or wordMs < Cadence.MIN_VISEME_DWELL_MS then
                    maxSlots = 1
                else
                    maxSlots = math.floor((wordMs / 55) + 0.5)
                    if maxSlots < 2 then maxSlots = 2 end
                end
                if maxSlots < 1 then maxSlots = 1 end
                if maxSlots > #visemes then maxSlots = #visemes end

                if maxSlots == 1 and #visemes > 1 then
                    local startsW = string.lower(string.sub(core, 1, 1)) == "w"
                    local chosenOne = visemes[1]
                    for vi = 1, #visemes do
                        local cand = visemes[vi]
                        if VOWEL_SHAPES[cand] and (cand ~= "vis_o" or not startsW) then
                            chosenOne = cand
                            break
                        end
                    end
                    beats[1] = { tMs = tMs, mouth = chosenOne }
                else
                    local slotMs = wordMs / maxSlots
                    for s = 0, maxSlots - 1 do
                        beats[#beats + 1] = {
                            tMs = tMs + (s * slotMs),
                            mouth = visemes[s + 1] or visemes[#visemes],
                        }
                    end
                end
                if pauseMs > 0 then
                    beats[#beats + 1] = { tMs = tMs + wordMs, mouth = restMouth }
                end
            end

            local tokReflex = (isStage and firstInStage) and segReflex or nil
            firstInStage = false

            tokens[#tokens + 1] = {
                text = word,
                stage = isStage,
                reflex = tokReflex,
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

-- Sample mouth shape, revealed word count, and optional stage-direction reflex at elapsedMs (zero allocations).
-- Returns: mouth, visibleCount, isSpeaking, isStage, isDone, stageReflex, activeTokenIdx
function Cadence.SampleSpeech(schedule, elapsedMs)
    if type(schedule) ~= "table" then
        return "neutral", 0, false, false, true, nil, 0
    end
    local rest = schedule.restingMouth or "neutral"
    local tokens = schedule.tokens
    if type(tokens) ~= "table" or #tokens == 0 then
        return rest, 0, false, false, true, nil, 0
    end
    local t = tonumber(elapsedMs) or 0
    if t >= (schedule.totalDurationMs or 0) then
        return rest, #tokens, false, false, true, nil, #tokens
    end
    if t < 0 then t = 0 end

    local visibleCount = 0
    local activeToken = nil
    local activeIdx = 0
    for i = 1, #tokens do
        local tok = tokens[i]
        if t >= tok.startMs then
            visibleCount = i
            if t < tok.endMs then
                activeToken = tok
                activeIdx = i
            end
        else
            break
        end
    end

    if not activeToken then
        return rest, visibleCount, true, false, false, nil, activeIdx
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

    return mouth, visibleCount, true, activeToken.stage == true, false, activeToken.reflex, activeIdx
end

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

-- Sample a looping or one-shot consumable facial activity (eat/drink/smoke/pills).
-- Returns: upper, blink, mouth, isDone
function Cadence.SampleActivity(activity, elapsedMs)
    if type(activity) ~= "table" or type(activity.beats) ~= "table" or #activity.beats == 0 then
        return nil, nil, nil, true
    end
    local beats = activity.beats
    local total = 0
    for i = 1, #beats do
        total = total + (tonumber(beats[i].durMs) or 0)
    end
    if total <= 0 then return nil, nil, nil, true end

    local t = math.max(0, tonumber(elapsedMs) or 0)
    if activity.loop == true then
        t = t % total
    elseif t >= total then
        local last = beats[#beats]
        return last.upper, last.blink, last.mouth, true
    end

    local acc = 0
    for i = 1, #beats do
        local b = beats[i]
        acc = acc + (tonumber(b.durMs) or 0)
        if t < acc then
            return b.upper, b.blink, b.mouth, false
        end
    end
    local last = beats[#beats]
    return last.upper, last.blink, last.mouth, activity.loop ~= true
end

return Cadence
