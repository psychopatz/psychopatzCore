-- PsychopatzSemanticVerbFrameParser_Parse: compositional verb-frame & spoken-gift role parser.
-- Kahlua2-safe Lua 5.1; <= 280 LOC.
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}
PsychopatzCore.ConvoEngine.NLU = PsychopatzCore.ConvoEngine.NLU or {}

local Semantics = PsychopatzCore.ConvoEngine.NLU
local IR = Semantics.IR
local Quantity = Semantics.Quantity
    or require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticQuantity"
local VerbFrame = Semantics.VerbFrameParser
local Internal = VerbFrame.Internal

local trim = Internal.Trim
local cleanNounPhrase = Internal.CleanNounPhrase
local resolveFrameAt = Internal.ResolveFrameAt
local matchParticipantWord = Internal.MatchParticipantWord
local isPrepAt = Internal.IsPrepAt

local function buildCandidate(normalized, frameID, frame, suffix, action, slots, priority)
    local finalAction = action
    local negated = slots.negated == true
    if negated then finalAction = VerbFrame.ResolveNegatedAction(action) end
    local ir = (Semantics.IR or IR).New({
        rawText = normalized.rawText,
        normalizedText = normalized.normalizedText,
        intent = slots.intent or frame.intent,
        speechAct = slots.speechAct or frame.speechAct,
        action = finalAction,
        subject = slots.subject,
        object = slots.object,
        target = slots.target,
        destination = slots.destination,
        source = slots.source,
        recipient = slots.recipient,
        confidence = slots.confidence or frame.confidence or 0.84,
        provenance = { provider = "lua", parser = "verb_frame", frameID = frameID },
        diagnostics = {
            parser = "lua_verb_frame",
            frameID = frameID,
            coverage = 1,
            noMatch = false,
            negated = negated,
        },
        extensions = slots.extensions,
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
        score = slots.confidence or frame.confidence or 0.84,
        confidence = slots.confidence or frame.confidence or 0.84,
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
        match = {
            consumed = #(normalized.tokens or {}),
            skipped = 0, unresolvedCount = 0, ambiguousCount = 0,
            fuzzyCount = 0, unmatchedCount = 0, fullCoverage = true,
        },
        ir = ir,
    }
end

local function cleanGiftModifierTail(rawItem)
    local s = trim(rawItem)
    s = s:gsub("%s+as%s+a%s+peace%s+offering%s*$", "")
    s = s:gsub("%s+especially%s+for%s+you%s*$", "")
    s = s:gsub("%s+just%s+for%s+you%s*$", "")
    s = s:gsub("%s+for%s+you%s*$", "")
    s = s:gsub("%s+especially%s*$", "")
    return trim(s)
end

local function buildSpokenGiftCandidate(normalized, rawItemPhrase, isPeace)
    local cleaned = cleanGiftModifierTail(rawItemPhrase)
    if cleaned == "" then return nil end
    local parsed = Quantity.Parse(cleaned)
    local itemText = (parsed.singular ~= "" and parsed.singular) or parsed.item or cleaned
    local qty = parsed.numeric or 1
    local frame = VerbFrame.Frames.GIFT_OFFER or { intent = "OFFER", speechAct = "OFFER", confidence = 0.91 }
    return buildCandidate(normalized, "GIFT_OFFER", frame, "spoken_gift", "GIFT", {
        intent = "OFFER",
        speechAct = "OFFER",
        subject = "ITEM",
        confidence = 0.91,
        object = {
            text = itemText,
            value = itemText,
            rawText = parsed.item ~= "" and parsed.item or cleaned,
            quantity = qty,
            unit = parsed.unit,
        },
        extensions = {
            quantity = qty,
            giftOffer = {
                mode = "explicit",
                channel = "semantic",
                isPeaceOffering = isPeace == true,
                unit = parsed.unit,
                rawItem = parsed.item,
            },
        },
    }, 75)
end

-- Flexible listener-directed spoken gift framing:
-- "heres an apple especially for you", "here are 2 apples for you",
-- "take these two apples", "have a couple of bandages",
-- "i brought you 3 cans of beans", "give you half a dozen bullets"
-- while preserving "take <item> from <container>" as REQUEST/FETCH.
local function tryParseSpokenGift(normalized, tokens)
    if normalized.isQuestion == true then return nil end
    local n = #tokens
    if n < 2 then return nil end
    local t1, t2, t3 = tokens[1], tokens[2], tokens[3]
    local rawLower = string.lower(tostring(normalized.normalizedText or table.concat(tokens, " ")))
    local isPeace = string.find(rawLower, "peace offering", 1, true) ~= nil
    local hasFrom = false
    for i = 2, n do
        if tokens[i] == "from" or tokens[i] == "out" then hasFrom = true; break end
    end
    local itemStart = nil
    if t1 == "here" and (t2 == "is" or t2 == "are" or t2 == "have") and n >= 3 then
        itemStart = 3
    elseif (t1 == "heres" or t1 == "here's") and n >= 2 then
        itemStart = 2
    elseif t1 == "take" and (t2 == "this" or t2 == "these") and not hasFrom and n >= 3 then
        itemStart = 3
    elseif t1 == "have" and not hasFrom and n >= 3
        and (t2 == "a" or t2 == "an" or t2 == "some" or t2 == "this" or t2 == "these"
            or Quantity.ParseNumberWord(t2) ~= nil)
    then
        itemStart = 2
    elseif t1 == "i" and (t2 == "brought" or t2 == "got" or t2 == "have") and t3 == "you" and n >= 4 then
        itemStart = 4
    elseif (t1 == "brought" or t1 == "give" or t1 == "hand" or t1 == "offer") and t2 == "you" and n >= 3 then
        itemStart = 3
    elseif t1 == "i" and (t2 == "give" or t2 == "offer" or t2 == "hand") and t3 == "you" and n >= 4 then
        itemStart = 4
    end
    if not itemStart or itemStart > n then return nil end
    local tail = trim(table.concat(tokens, " ", itemStart, n))
    return buildSpokenGiftCandidate(normalized, tail, isPeace)
end

function Internal.ParseInner(normalized, symbols, parseOpts)
    if type(normalized) ~= "table" then return nil, false end
    local tokens = normalized.tokens
    if type(tokens) ~= "table" or #tokens == 0 or #tokens > 16 then return nil, false end
    parseOpts = type(parseOpts) == "table" and parseOpts or {}
    local negated = parseOpts.negated == true
    local participants = parseOpts.groupParticipants
    local allowFuzzy = parseOpts.enableFuzzy ~= false

    local t1, t2, t3 = tokens[1], tokens[2], tokens[3]
    if (normalized.isQuestion == true and #tokens == 1)
        or (t1 == "got" and (t2 == "any" or t2 == "some" or t2 == "a"))
        or (t1 == "have" and (t2 == "any" or t2 == "some" or t2 == "a") and normalized.isQuestion == true)
        or (t1 == "do" and t2 == "you" and (t3 == "have" or t3 == "sell" or t3 == "buy"))
        or t1 == "buy" or t1 == "buying" or t1 == "sell" or t1 == "selling"
    then
        return nil, false
    end

    if not negated then
        local giftCand = tryParseSpokenGift(normalized, tokens)
        if giftCand then return giftCand, false end
    end

    local frameID, frame, verbEndIdx, usedFuzzy = nil, nil, 0, false
    local maxScan = math.min(#tokens, 3)
    for i = 1, maxScan do
        local fid, spec, endIdx, fuzzyHit = resolveFrameAt(symbols, tokens, i, allowFuzzy)
        if fid and spec then
            frameID, frame, verbEndIdx, usedFuzzy = fid, spec, endIdx, fuzzyHit == true
            if fid == "MOVE" then
                local matchedPhrase = (endIdx > i) and string.lower(table.concat(tokens, " ", i, endIdx)) or ""
                if matchedPhrase == "head home" then
                    return buildCandidate(normalized, "MOVE", spec, "adverbial", "MOVE_TO", {
                        target = "home", negated = negated,
                    }, 66), usedFuzzy
                end
                local nextIdx = endIdx + 1
                if nextIdx <= #tokens and tokens[nextIdx] == "and" then nextIdx = nextIdx + 1 end
                if nextIdx <= #tokens then
                    local subFid, subSpec, subEnd, subFuzzy = resolveFrameAt(symbols, tokens, nextIdx, allowFuzzy)
                    if subFid and subSpec and subFid ~= "MOVE" then
                        frameID, frame, verbEndIdx, usedFuzzy = subFid, subSpec, subEnd, subFuzzy == true
                    end
                end
            end
            break
        end
    end
    if not frame then return nil, usedFuzzy end

    local restStart = verbEndIdx + 1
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
        or tokens[restStart] == "still" or tokens[restStart] == "out" or tokens[restStart] == "off")
    then
        restStart = restStart + 1
    end

    local bareTail = restStart <= #tokens and trim(table.concat(tokens, " ", restStart, #tokens)) or ""
    if bareTail == "" or Internal.DEICTIC_HERE[bareTail]
        or (frame.bareAction == "FOLLOW" and (bareTail == "me" or bareTail == "with me" or bareTail == "us"))
    then
        if not frame.bareAction then return nil, usedFuzzy end
        return buildCandidate(normalized, frameID, frame, "bare", frame.bareAction, { negated = negated }, 60), usedFuzzy
    end
    if Internal.DEICTIC_THERE[bareTail] and frame.spatialAction then
        return buildCandidate(normalized, frameID, frame, "there", frame.spatialAction, {
            target = { reference = "THAT" }, negated = negated,
        }, 65), usedFuzzy
    end
    if frameID == "MOVE" and Internal.ADVERBIAL_LOCATIONS[bareTail] then
        return buildCandidate(normalized, frameID, frame, "adverbial", frame.spatialAction or "MOVE_TO", {
            target = Internal.ADVERBIAL_LOCATIONS[bareTail], negated = negated,
        }, 66), usedFuzzy
    end

    local firstPrepIdx = nil
    for i = restStart, #tokens do
        if isPrepAt(tokens, i, frame) then firstPrepIdx = i; break end
    end

    local directObj, ditransRecipient = nil, nil
    local objEnd = firstPrepIdx and (firstPrepIdx - 1) or #tokens
    if objEnd >= restStart then
        if frame.ditransitive == true and objEnd > restStart then
            local rec = matchParticipantWord(tokens[restStart], participants)
            if rec then
                ditransRecipient = rec
                directObj = cleanNounPhrase(tokens, restStart + 1, objEnd)
            end
        end
        if not directObj then directObj = cleanNounPhrase(tokens, restStart, objEnd) end
        if directObj == "" then directObj = nil end
    end

    local roles = {}
    if firstPrepIdx then
        local i = firstPrepIdx
        while i <= #tokens do
            local role, step = isPrepAt(tokens, i, frame)
            if role then
                local npStart, npEnd = i + step, i + step
                while npEnd <= #tokens do
                    if npEnd > npStart and isPrepAt(tokens, npEnd, frame) then break end
                    npEnd = npEnd + 1
                end
                npEnd = npEnd - 1
                if npEnd >= npStart then
                    local phrase = cleanNounPhrase(tokens, npStart, npEnd)
                    if phrase ~= "" and not roles[role] then roles[role] = phrase end
                end
                i = npEnd + 1
            else
                i = i + 1
            end
        end
    end

    local recipient, spatial, source = ditransRecipient or roles.recipient, roles.spatial, roles.source
    if directObj and frame.objectAction then
        if type(symbols) == "table" and not string.find(directObj, " ", 1, true) then
            for si = 1, #symbols do
                local s = symbols[si]
                if type(s) == "table" and s.matchType == "verb_form"
                    and (not s.verbForm or s.verbForm.form ~= "LEXEME")
                    and (s.startToken == nil or s.startToken >= restStart)
                    and string.lower(tostring(s.text or "")) == string.lower(directObj)
                then
                    return nil, usedFuzzy
                end
            end
        end
        local slots = { negated = negated, source = source, recipient = recipient }
        if frame.objectAsTarget == true then
            slots.target = directObj
            if spatial then slots.destination = spatial end
        else
            slots.object = directObj
            if spatial then slots.destination = spatial; slots.target = spatial end
        end
        return buildCandidate(normalized, frameID, frame, "transitive", frame.objectAction, slots, 66), usedFuzzy
    end

    if spatial and frame.spatialAction then
        local targetValue = Internal.DEICTIC_THERE[spatial] and { reference = "THAT" } or spatial
        return buildCandidate(normalized, frameID, frame, "spatial", frame.spatialAction, {
            target = targetValue, source = source, recipient = recipient, negated = negated,
        }, 65), usedFuzzy
    end

    return nil, usedFuzzy
end
