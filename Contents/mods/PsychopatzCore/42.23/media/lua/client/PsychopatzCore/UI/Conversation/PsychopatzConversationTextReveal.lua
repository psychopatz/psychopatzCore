-- Unified word-by-word LLM-style streaming text reveal + 1:1 emotive lip-sync bridge.
-- Consumed by PsychopatzConversationChat (Conversation GUI, Squad View, TradeWindow)
-- and PsychopatzConversationMsgInput (Compact Radio / Inline Transcript).
-- Pre-wrapped Markdown lines are never re-wrapped mid-stream (zero line-jump flicker,
-- zero raw '*' flashes). Safe in headless Lua tests (never stalls without a render loop).
-- 100% pure Lua / Kahlua2-safe (zero bare table.sort, zero hot-path closures).

local FacialCatalog = require "PsychopatzCore/Performance/PsychopatzFacialCatalog"
local FacialCadence = require "PsychopatzCore/Performance/PsychopatzFacialCadence"
local Facial = require "PsychopatzCore/Performance/PsychopatzPerformanceFacial"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}

local Conversation = PsychopatzCore.Conversation
local TextReveal = Conversation.TextReveal or {}
Conversation.TextReveal = TextReveal

local function getSettings()
    return Conversation and rawget(Conversation, "Settings") or nil
end

TextReveal.VERSION = 1
TextReveal.DEFAULT_WORDS_PER_SEC = 18
TextReveal.MAX_HOLD_MS = 12000
TextReveal.CURSOR_BLINK_MS = 420

local function nowMs(explicit)
    if explicit ~= nil then return tonumber(explicit) or 0 end
    if getTimeInMillis then return tonumber(getTimeInMillis()) or 0 end
    if getTimestampMs then return tonumber(getTimestampMs()) or 0 end
    return 0
end

function TextReveal.GetWordsPerSec()
    local settings = getSettings()
    if settings and type(settings.Get) == "function" then
        local wps = tonumber(settings.Get("textRevealWordsPerSec", TextReveal.DEFAULT_WORDS_PER_SEC))
        if wps ~= nil then
            if wps <= 0 then return 0 end
            if wps < 4 then return 4 end
            if wps > 40 then return 40 end
            return wps
        end
    end
    return TextReveal.DEFAULT_WORDS_PER_SEC
end

function TextReveal.IsEnabled()
    return TextReveal.GetWordsPerSec() > 0
end

function TextReveal.IsCursorEnabled()
    local settings = getSettings()
    if settings and type(settings.Get) == "function" then
        return settings.Get("textRevealCursor", true) ~= false
    end
    return true
end

local function extractFeelingOpts(message, opts)
    opts = type(opts) == "table" and opts or {}
    local perf = type(message) == "table" and type(message.performance) == "table" and message.performance or nil
    local feeling = opts.feeling
        or (type(message) == "table" and message.feeling)
        or (perf and perf.feeling)
    local family = opts.feelingFamily
        or (type(message) == "table" and message.feelingFamily)
        or (perf and perf.feelingFamily)
    local intensity = opts.intensity
        or (type(message) == "table" and message.feelingIntensity)
        or (perf and perf.feelingIntensity)
        or "moderate"
    if type(feeling) == "table" then
        family = family or feeling.feelingFamily or feeling.family
        intensity = feeling.feelingIntensity or feeling.intensity or intensity
        feeling = feeling.feeling or feeling.current or feeling.primary
    end
    local fSpec = FacialCatalog.GetFeeling(feeling or family)
    return fSpec.id, tostring(intensity or "moderate")
end

-- Create a word-by-word reveal state for a spoken line or message.
-- opts = { text, now, wordsPerSec, feeling, feelingFamily, intensity, portrait, body, speakerID, instant }
function TextReveal.Start(message, opts)
    opts = type(opts) == "table" and opts or {}
    local text = tostring(opts.text or (type(message) == "table" and message.text) or "")
    local wps = opts.wordsPerSec ~= nil and tonumber(opts.wordsPerSec) or TextReveal.GetWordsPerSec()
    local instant = (opts.instant == true) or (wps <= 0)
    local feeling, intensity = extractFeelingOpts(message, opts)
    local schedule = FacialCadence.BuildSpeechSchedule(text, {
        feeling = feeling,
        intensity = intensity,
        wordsPerSec = wps > 0 and wps or TextReveal.DEFAULT_WORDS_PER_SEC,
    })
    local totalWords = #(schedule.tokens or {})
    local startedAt = nowMs(opts.now)
    local state = {
        text = text,
        schedule = schedule,
        feeling = feeling,
        intensity = intensity,
        totalWords = totalWords,
        visibleWords = instant and totalWords or 0,
        complete = instant or totalWords == 0,
        startedAt = startedAt,
        hasTicked = false,
        lastMouth = nil,
        lastIsStage = false,
        lastReflexTok = 0,
        portrait = opts.portrait,
        body = opts.body,
        speakerID = opts.speakerID or (type(message) == "table" and message.speakerID) or nil,
        maxHoldAt = startedAt + math.min(TextReveal.MAX_HOLD_MS, (schedule.totalDurationMs or 0) + 900),
    }
    return state
end

function TextReveal.BindTargets(state, portrait, body)
    if type(state) ~= "table" then return false end
    if portrait ~= nil then state.portrait = portrait end
    if body ~= nil then state.body = body end
    return true
end

local function pushMouthToTargets(state, mouth, isStage, isComplete)
    local portrait = state.portrait
    local body = state.body
    if isComplete then
        if portrait and type(portrait.stopFacialSpeech) == "function" then
            pcall(portrait.stopFacialSpeech, portrait)
        end
        if body and Facial and type(Facial.StopBodySpeech) == "function" then
            pcall(Facial.StopBodySpeech, body)
        end
        return
    end
    if portrait and type(portrait.setFacialMouthOverride) == "function" then
        pcall(portrait.setFacialMouthOverride, portrait, mouth, isStage == true)
    end
    if body and Facial and type(Facial.SetBodyMouthOverride) == "function" then
        pcall(Facial.SetBodyMouthOverride, body, mouth, isStage == true)
    end
end

function TextReveal.Complete(state)
    if type(state) ~= "table" then return false end
    local wasIncomplete = not state.complete
    state.complete = true
    state.visibleWords = state.totalWords or 0
    state.lastMouth = nil
    state.lastIsStage = false
    if wasIncomplete then
        pushMouthToTargets(state, nil, false, true)
    end
    return wasIncomplete
end

-- Sample current streaming reveal cursor & drive 1:1 emotive lip-sync.
-- Returns: visibleWords, mouth, isSpeaking, isStage, isComplete
function TextReveal.Sample(state, explicitNow)
    if type(state) ~= "table" then
        return 0, "neutral", false, false, true
    end
    if state.complete then
        return state.totalWords or 0, state.schedule and state.schedule.restingMouth or "neutral", false, false, true
    end
    local now = nowMs(explicitNow)
    if not state.hasTicked then
        -- Anchor reveal clock on first rendered frame so queued delay never eats initial words.
        state.hasTicked = true
        state.startedAt = now
        state.maxHoldAt = now + math.min(TextReveal.MAX_HOLD_MS, (state.schedule.totalDurationMs or 0) + 900)
    end
    local elapsed = math.max(0, now - (state.startedAt or now))
    local mouth, visibleWords, isSpeaking, isStage, isDone, stageReflex, tokIdx = FacialCadence.SampleSpeech(state.schedule, elapsed)
    state.visibleWords = visibleWords
    if stageReflex and tokIdx ~= state.lastReflexTok then
        state.lastReflexTok = tokIdx
        if state.portrait and type(state.portrait.triggerFacialReflex) == "function" then
            pcall(state.portrait.triggerFacialReflex, state.portrait, stageReflex, { now = now })
        end
        if state.body and Facial and type(Facial.TriggerBodyReflex) == "function" then
            pcall(Facial.TriggerBodyReflex, state.body, stageReflex, { now = now })
        end
    end
    if isDone then
        state.complete = true
        state.lastMouth = nil
        state.lastIsStage = false
        pushMouthToTargets(state, nil, false, true)
        return state.totalWords or visibleWords, mouth, false, false, true
    end
    if state.lastMouth ~= mouth or state.lastIsStage ~= (isStage == true) then
        state.lastMouth = mouth
        state.lastIsStage = isStage == true
        pushMouthToTargets(state, mouth, isStage, false)
    end
    return visibleWords, mouth, isSpeaking, isStage, false
end

-- Returns true only when a live rendered reveal is actively streaming (headless-safe).
function TextReveal.IsHoldingSession(state, explicitNow)
    if type(state) ~= "table" or state.complete == true then return false end
    if state.hasTicked ~= true then return false end
    local now = nowMs(explicitNow)
    if now >= (state.maxHoldAt or 0) then
        TextReveal.Complete(state)
        return false
    end
    return true
end

-- Slice a single string to at most `wordBudget` whitespace-delimited words.
-- Returns: slicedText, wordsUsed, reachedLimit
function TextReveal.SliceTextWords(str, wordBudget)
    str = tostring(str or "")
    if str == "" then return "", 0, false end
    if wordBudget == nil then return str, 0, false end
    if wordBudget <= 0 then return "", 0, true end

    local count = 0
    local pos = 1
    local len = #str
    local lastEnd = 0
    while pos <= len do
        local wsStart, wsEnd = string.find(str, "%S+", pos)
        if not wsStart then
            -- Trailing spaces after allowed words
            return str, count, false
        end
        if count >= wordBudget then
            return string.sub(str, 1, lastEnd), count, true
        end
        count = count + 1
        lastEnd = wsEnd
        pos = wsEnd + 1
    end
    return str, count, false
end

local function drawStyledRun(panel, text, style, kind, cursorX, y, baseColor, accent, alpha)
    local color = baseColor
    if style == "stage" then
        color = { r = 0.68, g = 0.76, b = 0.71 }
    elseif style == "italic" then
        color = { r = 0.86, g = 0.91, b = 0.88 }
    elseif style == "link" then
        color = { r = 0.30, g = 0.82, b = 0.96 }
    elseif style == "code" then
        color = { r = 0.92, g = 0.78, b = 0.48 }
    elseif kind == "heading" then
        color = accent
    end
    local font = UIFont and UIFont.Small or nil
    panel:drawText(text, cursorX, y, color.r, color.g, color.b, alpha, font)
    if style == "bold" or kind == "heading" then
        panel:drawText(text, cursorX + 1, y, color.r, color.g, color.b, alpha, font)
    end
end

-- Draw pre-wrapped Markdown lines strictly up to `wordLimit` words (zero reflow flicker),
-- optionally rendering a blinking accent bar cursor at the exact streaming tip.
function TextReveal.DrawFormattedLines(
    panel, lines, startX, startY, lineH, clipTop, clipBottom,
    baseColor, accent, alpha, wordLimit, showCursor, explicitNow, measureFn
)
    if type(lines) ~= "table" or #lines == 0 then return 0 end
    local remaining = tonumber(wordLimit) or 0
    local tipX = startX
    local tipY = startY
    local drewAny = false

    for lineIndex = 1, #lines do
        if remaining <= 0 and drewAny then break end
        local line = lines[lineIndex]
        local ly = startY + (lineIndex - 1) * lineH
        local visibleRow = (ly >= clipTop - 1 and ly + lineH <= clipBottom + 2)

        if type(line) ~= "table" then
            local sliced, used = TextReveal.SliceTextWords(tostring(line or ""), remaining)
            remaining = remaining - used
            if sliced ~= "" then
                drewAny = true
                if visibleRow then
                    local font = UIFont and UIFont.Small or nil
                    panel:drawText(sliced, startX, ly, baseColor.r, baseColor.g, baseColor.b, alpha, font)
                end
                tipX = startX + (measureFn and measureFn(sliced) or (#sliced * 7))
                tipY = ly
            end
        else
            local runs = line.runs or {}
            local cursorX = startX
            for r = 1, #runs do
                if remaining <= 0 then break end
                local run = runs[r]
                local runText = tostring(run and run.text or "")
                local sliced, used, capped = TextReveal.SliceTextWords(runText, remaining)
                remaining = remaining - used
                if sliced ~= "" then
                    drewAny = true
                    if visibleRow then
                        drawStyledRun(panel, sliced, run.style or "normal", line.kind, cursorX, ly, baseColor, accent, alpha)
                    end
                    cursorX = cursorX + (measureFn and measureFn(sliced) or (#sliced * 7))
                    tipX = cursorX
                    tipY = ly
                end
                if capped then break end
            end
        end
    end

    if showCursor and TextReveal.IsCursorEnabled() and panel.drawRect then
        local now = nowMs(explicitNow)
        local blinkOn = (math.floor(now / TextReveal.CURSOR_BLINK_MS) % 2) == 0
        if blinkOn and tipY >= clipTop - 1 and tipY + lineH <= clipBottom + 2 then
            local barH = math.max(8, lineH - 4)
            panel:drawRect(tipX + 2, tipY + 2, 3, barH, alpha * 0.92, accent.r, accent.g, accent.b)
        end
    end

    return tipX, tipY
end

return TextReveal
