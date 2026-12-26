-- PsychopatzSemanticVerbFrameParser_Parse: fuzzy verb lookup and compositional frame parser.
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Semantics = PsychopatzCore.ConvoEngine.NLU
local IR = Semantics.IR
local VerbFrame = Semantics.VerbFrameParser
local Internal = VerbFrame.Internal

local TWO_WORD_PREPS = {
    ["next to"]   = "spatial",
    ["over by"]   = "spatial",
    ["over at"]   = "spatial",
    ["close to"]  = "spatial",
    ["front of"]  = "spatial",
    ["in front"]  = "spatial",
    ["out of"]    = "source",
}

local ONE_WORD_PREPS = {
    at      = "spatial",
    by      = "spatial",
    near    = "spatial",
    beside  = "spatial",
    around  = "spatial",
    ["in"]  = "spatial",
    inside  = "spatial",
    on      = "spatial",
    onto    = "spatial",
    to      = "to",
    toward  = "spatial",
    towards = "spatial",
    into    = "spatial",
    behind  = "spatial",
    from    = "source",
    ["for"] = "recipient",
}

local LEADING_DETERMINERS = {
    the = true, a = true, an = true, some = true, any = true,
    this = true, that = true, these = true, those = true,
    nearest = true, closest = true, my = true, our = true, your = true,
}

local RECIPIENT_PRONOUNS = {
    me = true, us = true, him = true, her = true, them = true,
}

local DEICTIC_THERE = {
    there = true,
    ["over there"] = true,
}

local DEICTIC_HERE = {
    here = true,
    ["right here"] = true,
    put = true,
}

local NON_IMPERATIVE_FORMS = {
    THIRD_PERSON = true,
    PAST = true,
    PARTICIPLE = true,
    PROGRESSIVE = true,
}

local function trim(s)
    return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function cleanNounPhrase(tokens, startIdx, endIdx)
    local out = {}
    local idx = startIdx
    while idx <= endIdx and LEADING_DETERMINERS[tokens[idx]] do
        idx = idx + 1
    end
    for i = idx, endIdx do
        if tokens[i] and tokens[i] ~= "" then
            out[#out + 1] = tokens[i]
        end
    end
    return trim(table.concat(out, " "))
end

local function isEditDistanceOne(a, b)
    local la = #a
    local lb = #b
    local diff = la - lb
    if diff < -1 or diff > 1 then return false end
    if a == b then return false end
    if diff == 0 then
        local mismatches = 0
        local firstIdx = nil
        for i = 1, la do
            if string.byte(a, i) ~= string.byte(b, i) then
                mismatches = mismatches + 1
                if mismatches == 1 then
                    firstIdx = i
                elseif mismatches == 2 then
                    if i == firstIdx + 1
                        and string.byte(a, firstIdx) == string.byte(b, i)
                        and string.byte(a, i) == string.byte(b, firstIdx)
                    then
                        -- keep scanning to ensure no further mismatches
                    else
                        return false
                    end
                else
                    return false
                end
            end
        end
        return mismatches == 1 or mismatches == 2
    end
    local shorter, longer = a, b
    local ls, ll = la, lb
    if la > lb then
        shorter, longer = b, a
        ls, ll = lb, la
    end
    local i = 1
    local j = 1
    local skipped = false
    while i <= ls and j <= ll do
        if string.byte(shorter, i) == string.byte(longer, j) then
            i = i + 1
            j = j + 1
        elseif not skipped then
            skipped = true
            j = j + 1
        else
            return false
        end
    end
    return true
end

local function fuzzyLookupVerbFrame(word)
    local lw = string.lower(tostring(word or ""))
    if #lw < 4 then return nil, nil end
    local matchedFrameID = nil
    local list = VerbFrame._wordList
    for i = 1, #list do
        local candidateWord = list[i]
        if lw ~= (candidateWord .. "s") and isEditDistanceOne(lw, candidateWord) then
            local fid = VerbFrame.VerbAliases["word:" .. candidateWord]
            if fid then
                if matchedFrameID and matchedFrameID ~= fid then
                    return nil, nil
                end
                matchedFrameID = fid
            end
        end
    end
    if matchedFrameID and VerbFrame.Frames[matchedFrameID] then
        return matchedFrameID, VerbFrame.Frames[matchedFrameID]
    end
    return nil, nil
end

local function resolveFrameAt(symbols, tokens, index, allowFuzzy)
    local sym = symbols and symbols[index] or nil
    if sym and sym.kind == "concept" and sym.id then
        local form = type(sym.verbForm) == "table" and sym.verbForm.form or sym.form
        if NON_IMPERATIVE_FORMS[form] then
            return nil, nil, index, false
        end
        local fid = VerbFrame.VerbAliases["concept:" .. string.upper(tostring(sym.id))]
        if fid and VerbFrame.Frames[fid] then
            return fid, VerbFrame.Frames[fid], (sym.endToken or index), false
        end
    end
    local w = tokens[index]
    if w then
        local fid = VerbFrame.VerbAliases["word:" .. string.lower(w)]
        if fid and VerbFrame.Frames[fid] then
            return fid, VerbFrame.Frames[fid], index, false
        end
        if allowFuzzy then
            local fuzzyFid, fuzzySpec = fuzzyLookupVerbFrame(w)
            if fuzzyFid and fuzzySpec then
                return fuzzyFid, fuzzySpec, index, true
            end
        end
    end
    return nil, nil, index, false
end

local function matchParticipantWord(word, participants)
    if not word then return nil end
    local lw = string.lower(word)
    if RECIPIENT_PRONOUNS[lw] then return lw end
    if type(participants) ~= "table" then return nil end
    for i = 1, #participants do
        local p = participants[i]
        if type(p) == "table" then
            local names = { p.firstName, p.forename, p.name, p.nickname }
            for j = 1, #names do
                if type(names[j]) == "string" and string.lower(names[j]) == lw then
                    return tostring(p.id or p.npcID or lw)
                end
            end
        end
    end
    return nil
end

local function isPrepAt(tokens, i, frame)
    if i + 1 <= #tokens then
        local two = tokens[i] .. " " .. tokens[i + 1]
        if TWO_WORD_PREPS[two] then
            return TWO_WORD_PREPS[two], 2
        end
    end
    local one = ONE_WORD_PREPS[tokens[i]]
    if one then
        if one == "to" then
            return (frame and frame.toRole) or "spatial", 1
        end
        return one, 1
    end
    return nil, 0
end

local function buildCandidate(normalized, frameID, frame, suffix, action, slots, priority)
    local finalAction = action
    local negated = slots.negated == true
    if negated then
        finalAction = VerbFrame.ResolveNegatedAction(action)
    end
    local ir = (Semantics.IR or IR).New({
        rawText = normalized.rawText,
        normalizedText = normalized.normalizedText,
        intent = frame.intent,
        speechAct = frame.speechAct,
        action = finalAction,
        object = slots.object,
        target = slots.target,
        destination = slots.destination,
        source = slots.source,
        recipient = slots.recipient,
        confidence = frame.confidence or 0.84,
        provenance = { provider = "lua", parser = "verb_frame", frameID = frameID },
        diagnostics = {
            parser = "lua_verb_frame",
            frameID = frameID,
            coverage = 1,
            noMatch = false,
            negated = negated,
        },
    })
    if negated then
        ir.polarity = "negative"
        ir.extensions = type(ir.extensions) == "table" and ir.extensions or {}
        ir.extensions.negated = true
        ir.extensions.originalAction = action
    end
    return {
        patternId = "core.verb_frame." .. string.lower(frameID) .. "." .. suffix,
        source = "verb_frame",
        score = frame.confidence or 0.84,
        confidence = frame.confidence or 0.84,
        priority = priority or 65,
        captures = {
            object = slots.object,
            target = slots.target,
            destination = slots.destination,
            source = slots.source,
            recipient = slots.recipient,
        },
        typedCaptures = {
            object = slots.object,
            target = slots.target,
            destination = slots.destination,
            source = slots.source,
            recipient = slots.recipient,
        },
        metadata = { verbFrame = frameID, negated = negated },
        match = { consumed = #(normalized.tokens or {}), skipped = 0, unresolvedCount = 0, ambiguousCount = 0, fuzzyCount = 0, unmatchedCount = 0, fullCoverage = true },
        ir = ir,
    }
end

function Internal.ParseInner(normalized, symbols, parseOpts)
    if type(normalized) ~= "table" then return nil, false end
    local tokens = normalized.tokens
    if type(tokens) ~= "table" or #tokens == 0 or #tokens > 16 then return nil, false end
    parseOpts = type(parseOpts) == "table" and parseOpts or {}
    local negated = parseOpts.negated == true
    local participants = parseOpts.groupParticipants
    local allowFuzzy = parseOpts.enableFuzzy ~= false

    -- Never misread possession/trade stock queries ("got any bandages?",
    -- "do you have food?", "buy seafood", or bare 1-word "bandages?") as imperative verb frames.
    local t1, t2, t3 = tokens[1], tokens[2], tokens[3]
    if (normalized.isQuestion == true and #tokens == 1)
        or (t1 == "got" and (t2 == "any" or t2 == "some" or t2 == "a"))
        or (t1 == "have" and (t2 == "any" or t2 == "some" or t2 == "a"))
        or (t1 == "do" and t2 == "you" and (t3 == "have" or t3 == "sell" or t3 == "buy"))
        or t1 == "buy" or t1 == "buying" or t1 == "sell" or t1 == "selling"
    then
        return nil, false
    end

    local frameID, frame, verbEndIdx, usedFuzzy = nil, nil, 0, false
    local maxScan = math.min(#tokens, 3)
    for i = 1, maxScan do
        local fid, spec, endIdx, fuzzyHit = resolveFrameAt(symbols, tokens, i, allowFuzzy)
        if fid and spec then
            frameID, frame, verbEndIdx = fid, spec, endIdx
            usedFuzzy = fuzzyHit == true
            if fid == "MOVE" then
                local nextIdx = endIdx + 1
                if nextIdx <= #tokens and tokens[nextIdx] == "and" then
                    nextIdx = nextIdx + 1
                end
                if nextIdx <= #tokens then
                    local subFid, subSpec, subEnd, subFuzzy = resolveFrameAt(symbols, tokens, nextIdx, allowFuzzy)
                    if subFid and subSpec and subFid ~= "MOVE" then
                        frameID, frame, verbEndIdx = subFid, subSpec, subEnd
                        usedFuzzy = subFuzzy == true
                    end
                end
            end
            break
        end
    end
    if not frame then return nil, usedFuzzy end

    local restStart = verbEndIdx + 1
    -- Never let WAIT ("wait", "hold") steal elliptical interrogatives like
    -- "wait why?" or "wait what?" that belong to FollowUp resolution.
    if frameID == "WAIT" and restStart <= #tokens then
        local nxt = tokens[restStart]
        if nxt == "why" or nxt == "what" or nxt == "who" or nxt == "where" or nxt == "when" or nxt == "how" or nxt == "huh" then
            return nil, usedFuzzy
        end
    end
    if restStart <= #tokens and tokens[restStart] == "fire"
        and (tokens[verbEndIdx] == "hold" or tokens[verbEndIdx] == "cease")
    then
        return buildCandidate(normalized, "ATTACK", VerbFrame.Frames.ATTACK or frame, "hold_fire", "HOLD_FIRE", {
            negated = true,
        }, 68), usedFuzzy
    end
    if restStart <= #tokens and (tokens[restStart] == "down" or tokens[restStart] == "up"
        or tokens[restStart] == "still" or tokens[restStart] == "out"
        or tokens[restStart] == "off")
    then
        restStart = restStart + 1
    end

    local bareTail = restStart <= #tokens and trim(table.concat(tokens, " ", restStart, #tokens)) or ""

    if bareTail == "" or DEICTIC_HERE[bareTail]
        or (frame.bareAction == "FOLLOW" and (bareTail == "me" or bareTail == "with me" or bareTail == "us"))
    then
        if not frame.bareAction then return nil, usedFuzzy end
        return buildCandidate(normalized, frameID, frame, "bare", frame.bareAction, {
            negated = negated,
        }, 60), usedFuzzy
    end

    if DEICTIC_THERE[bareTail] and frame.spatialAction then
        return buildCandidate(normalized, frameID, frame, "there", frame.spatialAction, {
            target = { reference = "THAT" },
            negated = negated,
        }, 65), usedFuzzy
    end

    local firstPrepIdx = nil
    for i = restStart, #tokens do
        local role = isPrepAt(tokens, i, frame)
        if role then
            firstPrepIdx = i
            break
        end
    end

    local directObj = nil
    local ditransRecipient = nil
    local objEnd = firstPrepIdx and (firstPrepIdx - 1) or #tokens
    if objEnd >= restStart then
        if frame.ditransitive == true and objEnd > restStart then
            local rec = matchParticipantWord(tokens[restStart], participants)
            if rec then
                ditransRecipient = rec
                directObj = cleanNounPhrase(tokens, restStart + 1, objEnd)
            end
        end
        if not directObj then
            directObj = cleanNounPhrase(tokens, restStart, objEnd)
        end
        if directObj == "" then directObj = nil end
    end

    local roles = {}
    if firstPrepIdx then
        local i = firstPrepIdx
        while i <= #tokens do
            local role, step = isPrepAt(tokens, i, frame)
            if role then
                local npStart = i + step
                local npEnd = npStart
                while npEnd <= #tokens do
                    local nextRole = isPrepAt(tokens, npEnd, frame)
                    if npEnd > npStart and nextRole then break end
                    npEnd = npEnd + 1
                end
                npEnd = npEnd - 1
                if npEnd >= npStart then
                    local phrase = cleanNounPhrase(tokens, npStart, npEnd)
                    if phrase ~= "" and not roles[role] then
                        roles[role] = phrase
                    end
                end
                i = npEnd + 1
            else
                i = i + 1
            end
        end
    end

    local recipient = ditransRecipient or roles.recipient
    local spatial = roles.spatial
    local source = roles.source

    if directObj and frame.objectAction then
        if type(symbols) == "table" and not string.find(directObj, " ", 1, true) then
            for si = restStart, #tokens do
                local s = symbols[si]
                if type(s) == "table" and s.matchType == "verb_form"
                    and string.lower(tostring(s.text or "")) == string.lower(directObj)
                then
                    return nil, usedFuzzy
                end
            end
        end
        local slots = {
            negated = negated,
            source = source,
            recipient = recipient,
        }
        if frame.objectAsTarget == true then
            slots.target = directObj
            if spatial then slots.destination = spatial end
        else
            slots.object = directObj
            if spatial then
                slots.destination = spatial
                slots.target = spatial
            end
        end
        return buildCandidate(normalized, frameID, frame, "transitive", frame.objectAction, slots, 66), usedFuzzy
    end

    if spatial and frame.spatialAction then
        local targetValue = DEICTIC_THERE[spatial] and { reference = "THAT" } or spatial
        return buildCandidate(normalized, frameID, frame, "spatial", frame.spatialAction, {
            target = targetValue,
            source = source,
            recipient = recipient,
            negated = negated,
        }, 65), usedFuzzy
    end

    return nil, usedFuzzy
end
