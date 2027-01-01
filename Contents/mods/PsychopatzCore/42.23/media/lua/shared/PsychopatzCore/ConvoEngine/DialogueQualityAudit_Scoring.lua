-- DialogueQualityAudit_Scoring: per-pool and per-story 0..100 quality scorers.
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local ConvoEngine = PsychopatzCore.ConvoEngine
local Audit = ConvoEngine.DialogueQualityAudit
local Internal = Audit.Internal
local trim = Internal.Trim
local isHighFrequencyPool = Internal.IsHighFrequencyPool
local checkLineHygiene = Internal.CheckLineHygiene
local checkChoiceLabelPerspective = Internal.CheckChoiceLabelPerspective

local function getPerformanceAnimations()
    local Anims = PsychopatzCore and PsychopatzCore.Performance
        and PsychopatzCore.Performance.Animations or nil
    if Anims and type(Anims.Get) == "function" then return Anims end
    local ok, mod = pcall(require, "PsychopatzCore/Performance/PsychopatzPerformanceAnimations")
    if ok and type(mod) == "table" then
        pcall(require, "PsychopatzCore/Definitions/Animations/CoreGestures")
        pcall(require, "PsychopatzCore/Definitions/Animations/CoreEmotions")
        return mod
    end
    return nil
end

local function checkPerformanceAnimID(animID, location, outIssues)
    local id = trim(animID)
    if id == "" then return end
    local Anims = getPerformanceAnimations()
    if not Anims then return end
    local found = Anims.Get(id)
    if not found and type(Anims.GetPool) == "function" then
        local pool = Anims.GetPool(id)
        if type(pool) == "table" and #pool > 0 then found = pool[1] end
    end
    if not found then
        outIssues[#outIssues + 1] = {
            severity = "error",
            kind = "unknown_performance_anim",
            location = location,
            detail = "unresolved animation id '" .. id .. "'",
        }
    end
end

local function getFacialPacks()
    local packs = PsychopatzCore and PsychopatzCore.Performance
        and PsychopatzCore.Performance.Facial
        and PsychopatzCore.Performance.Facial.Packs or nil
    if packs and type(packs.GetReflex) == "function" then return packs end
    local ok, mod = pcall(require, "PsychopatzCore/Performance/PsychopatzFacialPacks")
    return (ok and type(mod) == "table") and mod or nil
end

local function checkPerformanceField(perf, location, outIssues)
    if perf == nil then return end
    if type(perf) == "string" then
        checkPerformanceAnimID(perf, location, outIssues)
        return
    end
    if type(perf) ~= "table" then return end
    local keys = { "anim", "portraitAnim", "bodyAnim", "playerAnim" }
    for i = 1, #keys do
        local v = perf[keys[i]]
        if type(v) == "string" and trim(v) ~= "" then
            checkPerformanceAnimID(v, location .. "." .. keys[i], outIssues)
        end
    end
    local reflexId = (type(perf.reflex) == "string" and trim(perf.reflex) ~= "") and trim(perf.reflex)
        or (type(perf.facial) == "table" and type(perf.facial.reflex) == "string" and trim(perf.facial.reflex) ~= "" and trim(perf.facial.reflex))
        or nil
    if reflexId then
        local packs = getFacialPacks()
        if packs and type(packs.GetReflex) == "function" and not packs.GetReflex(reflexId) then
            outIssues[#outIssues + 1] = {
                severity = "error",
                kind = "unknown_performance_reflex",
                location = location .. ".reflex",
                detail = "unresolved facial reflex id '" .. reflexId .. "'",
            }
        end
    end
    local activityId = type(perf.facial) == "table" and type(perf.facial.activity) == "string"
        and trim(perf.facial.activity) ~= "" and trim(perf.facial.activity) or nil
    if activityId then
        local packs = getFacialPacks()
        if packs and type(packs.GetActivity) == "function" and not packs.GetActivity(activityId) then
            outIssues[#outIssues + 1] = {
                severity = "error",
                kind = "unknown_performance_activity",
                location = location .. ".facial.activity",
                detail = "unresolved facial activity id '" .. activityId .. "'",
            }
        end
    end
end

local function checkWhenKeys(when, knownKeys, location, outIssues)
    if type(when) ~= "table" or type(knownKeys) ~= "table" then return end
    for k in pairs(when) do
        if not knownKeys[k] then
            outIssues[#outIssues + 1] = {
                severity = "error",
                kind = "unknown_when_key",
                location = location,
                detail = tostring(k),
            }
        end
    end
end

local function checkFeelingValues(when, location, outIssues, feelingsTargeted, familiesTargeted)
    if type(when) ~= "table" then return false, false, false end
    local fMap = Audit.FEELING_TO_FAMILY or {}
    local famSet = Audit.CANONICAL_FEELING_FAMILIES or {}
    local intSet = Audit.CANONICAL_FEELING_INTENSITIES or {}
    local sawAny, sawPos, sawNeg = false, false, false

    local function checkField(val, validTable, kindLabel, onValid)
        if val == nil then return end
        sawAny = true
        if type(val) == "table" then
            for i = 1, #val do
                local item = string.lower(tostring(val[i] or ""))
                if not validTable[item] then
                    outIssues[#outIssues + 1] = {
                        severity = "error",
                        kind = "invalid_feeling_value",
                        location = location,
                        detail = kindLabel .. "=" .. tostring(val[i]),
                    }
                elseif onValid then
                    onValid(item)
                end
            end
        else
            local item = string.lower(tostring(val))
            if not validTable[item] then
                outIssues[#outIssues + 1] = {
                    severity = "error",
                    kind = "invalid_feeling_value",
                    location = location,
                    detail = kindLabel .. "=" .. tostring(val),
                }
            elseif onValid then
                onValid(item)
            end
        end
    end

    local function markFeeling(f)
        if feelingsTargeted then feelingsTargeted[f] = true end
        local fam = fMap[f]
        if fam == "positive" then sawPos = true
        elseif fam == "aversive" or fam == "vulnerable" then sawNeg = true end
    end

    local function markFamily(fam)
        if familiesTargeted then familiesTargeted[fam] = true end
        if fam == "positive" then sawPos = true
        elseif fam == "aversive" or fam == "vulnerable" then sawNeg = true end
    end

    checkField(when.feeling, fMap, "feeling", markFeeling)
    checkField(when.secondaryFeeling, fMap, "secondaryFeeling", markFeeling)
    checkField(when.notFeeling, fMap, "notFeeling", nil)
    checkField(when.feelingFamily, famSet, "feelingFamily", markFamily)
    checkField(when.notFeelingFamily, famSet, "notFeelingFamily", nil)
    checkField(when.feelingIntensity, intSet, "feelingIntensity", nil)

    return sawAny, sawPos, sawNeg
end

function Audit.ScorePool(poolID, options)
    options = type(options) == "table" and options or {}
    local Dialogue = ConvoEngine.Dialogue
    local pool = Dialogue._pools and Dialogue._pools[poolID] or nil
    if not pool then return nil, "pool_not_found" end

    local variants = pool.variants or {}
    local highFreq = isHighFrequencyPool(poolID)
    local issues = {}
    local deficits = {}
    local distinctLines = {}
    local totalLineCount = 0
    local uniqueLineCount = 0
    local duplicateLines = 0
    local hasPos, hasNeg, hasBond, hasTrait, hasFeeling = false, false, false, false, false
    local feelingsTargeted = {}
    local familiesTargeted = {}

    local isMinimal = false
    for vi = 1, #variants do
        local v = variants[vi]
        if v.allowMinimal == true or (type(v.tags) == "table" and (v.tags.minimal == true or v.tags[1] == "minimal")) then
            isMinimal = true
        end
        local w = type(v.when) == "table" and v.when or {}
        if options.checkWhenKeys ~= false then
            checkWhenKeys(w, Dialogue.KnownWhenKeys, tostring(poolID) .. ":" .. tostring(v.id), issues)
        end
        if v.performance ~= nil then
            checkPerformanceField(v.performance, tostring(poolID) .. ":" .. tostring(v.id) .. ".performance", issues)
        end
        local fAny, fPos, fNeg = checkFeelingValues(w, tostring(poolID) .. ":" .. tostring(v.id), issues, feelingsTargeted, familiesTargeted)
        if fAny then hasFeeling = true end
        if fPos or w.stance == "positive" or w.relationQuadrant == "admire" or w.socialStyle ~= nil then
            hasPos = true
        end
        if fNeg or w.stance == "negative" or w.relationQuadrant == "despise" or w.relationQuadrant == "fear"
            or w.isEstranged == true or w.annoyed == true or w.fed_up == true
        then
            hasNeg = true
        end
        if w.bondClass or w.relBond or w.bondKind or w.relationQuadrant or w.isEstranged ~= nil then
            hasBond = true
        end
        if w.traits or w.notTraits or w.playerTraits then
            hasTrait = true
        end
        local vLines = v.lines or {}
        for li = 1, #vLines do
            local rawText = type(vLines[li]) == "table" and vLines[li].text or vLines[li]
            totalLineCount = totalLineCount + 1
            local loc = tostring(poolID) .. ":" .. tostring(v.id) .. "#" .. tostring(li)
            checkLineHygiene(rawText, loc, issues)
            local norm = string.lower(trim(rawText))
            if norm ~= "" then
                if distinctLines[norm] then
                    duplicateLines = duplicateLines + 1
                    issues[#issues + 1] = { severity = "warning", kind = "duplicate_line", location = loc, detail = string.sub(rawText, 1, 64) }
                else
                    distinctLines[norm] = true
                    uniqueLineCount = uniqueLineCount + 1
                end
            end
        end
    end

    local score = 100
    if not isMinimal then
        if #variants <= 1 then
            score = score - (highFreq and 40 or 25)
            deficits[#deficits + 1] = "single_variant_pool"
        elseif highFreq and #variants < 3 then
            score = score - 20
            deficits[#deficits + 1] = "low_variant_count(" .. tostring(#variants) .. "<3)"
        end
        if uniqueLineCount < (highFreq and 6 or 2) then
            score = score - (highFreq and 20 or 15)
            deficits[#deficits + 1] = "low_line_variety(" .. tostring(uniqueLineCount) .. ")"
        end
        if highFreq and not (hasPos and hasNeg) then
            score = score - 15
            deficits[#deficits + 1] = "missing_stance_contrast"
        end
        if highFreq and not hasBond then
            score = score - 10
            deficits[#deficits + 1] = "no_bond_or_quadrant_awareness"
        end
    end
    if duplicateLines > 0 then
        score = score - math.min(20, duplicateLines * 5)
        deficits[#deficits + 1] = "duplicate_lines(" .. tostring(duplicateLines) .. ")"
    end
    for i = 1, #issues do
        if issues[i].severity == "error" then
            score = score - 25
        end
    end
    if score < 0 then score = 0 end

    return {
        id = poolID,
        kind = "pool",
        owner = variants[1] and variants[1].owner or "unknown",
        highFrequency = highFreq,
        score = score,
        variantCount = #variants,
        totalLines = totalLineCount,
        uniqueLines = uniqueLineCount,
        duplicateLines = duplicateLines,
        hasPos = hasPos,
        hasNeg = hasNeg,
        hasBond = hasBond,
        hasTrait = hasTrait,
        hasFeeling = hasFeeling,
        feelingsTargeted = feelingsTargeted,
        familiesTargeted = familiesTargeted,
        deficits = deficits,
        issues = issues,
    }
end

function Audit.ScoreStory(storyID)
    local Dialogue = ConvoEngine.Dialogue
    local Stories = ConvoEngine.DialogueStories
    local s = Stories.Get(storyID)
    if not s or type(s.choices) ~= "table" then return nil, "story_not_found" end

    local issues = {}
    local deficits = {}
    local maxDepthReached = 1
    local totalChoices = 0
    local singleSayRootChoices = 0
    local hasBond = false
    local hasEffectsOrAction = false
    local lowChoiceBranches = 0
    local missingBias = 0
    local missingSay = 0

    local openPool = s.openingPoolID and Dialogue._pools and Dialogue._pools[s.openingPoolID] or nil
    local openVariants = openPool and openPool.variants or {}
    for oi = 1, #openVariants do
        local ov = openVariants[oi]
        local ow = type(ov.when) == "table" and ov.when or {}
        checkWhenKeys(ow, Dialogue.KnownWhenKeys, storyID .. ".opening:" .. tostring(ov.id), issues)
        if ov.performance ~= nil then
            checkPerformanceField(ov.performance, storyID .. ".opening:" .. tostring(ov.id) .. ".performance", issues)
        end
        if ow.bondClass or ow.relBond or ow.bondKind or ow.relationQuadrant or ow.isEstranged ~= nil then
            hasBond = true
        end
        for li = 1, #(ov.lines or {}) do
            local txt = type(ov.lines[li]) == "table" and ov.lines[li].text or ov.lines[li]
            checkLineHygiene(txt, storyID .. ".opening:" .. tostring(ov.id), issues)
        end
    end

    local function walk(list, depth, path)
        if depth > maxDepthReached then maxDepthReached = depth end
        if s.allowFewChoices ~= true and #list < 3 then
            lowChoiceBranches = lowChoiceBranches + 1
            issues[#issues + 1] = { severity = "error", kind = "fewer_than_3_choices", location = storyID .. ":" .. path, detail = tostring(#list) .. " choices" }
        end
        for i = 1, #list do
            local c = list[i]
            totalChoices = totalChoices + 1
            local cPath = path .. "." .. tostring(c.id or i)
            if type(c.label) == "string" and trim(c.label) ~= "" and type(checkChoiceLabelPerspective) == "function" then
                checkChoiceLabelPerspective(c.label, c.kind, storyID .. ":" .. cPath .. ".label", issues)
            end
            if c.playerPerformance ~= nil or c._playerPerformance ~= nil then
                checkPerformanceField(c._playerPerformance or c.playerPerformance, storyID .. ":" .. cPath .. ".playerPerformance", issues)
            end
            if type(c.aiBias) ~= "table" then
                missingBias = missingBias + 1
                issues[#issues + 1] = { severity = "error", kind = "missing_ai_bias", location = storyID .. ":" .. cPath, detail = "missing aiBias" }
            end
            if type(c.say) == "string" and trim(c.say) ~= "" then
                checkLineHygiene(c.say, storyID .. ":" .. cPath .. ".say", issues)
                if depth == 1 then singleSayRootChoices = singleSayRootChoices + 1 end
            elseif type(c.say) == "table" and #c.say > 0 then
                for si = 1, #c.say do
                    checkLineHygiene(c.say[si], storyID .. ":" .. cPath .. ".say#" .. tostring(si), issues)
                end
                if depth == 1 and #c.say < 2 then singleSayRootChoices = singleSayRootChoices + 1 end
            else
                missingSay = missingSay + 1
                issues[#issues + 1] = { severity = "error", kind = "missing_say", location = storyID .. ":" .. cPath, detail = "missing spoken say" }
            end
            for _, r in ipairs(c.replies or {}) do
                local rw = type(r.when) == "table" and r.when or {}
                checkWhenKeys(rw, Dialogue.KnownWhenKeys, storyID .. ":" .. cPath .. "->" .. tostring(r.id), issues)
                if r.performance ~= nil then
                    checkPerformanceField(r.performance, storyID .. ":" .. cPath .. "->" .. tostring(r.id) .. ".performance", issues)
                end
                if rw.bondClass or rw.relBond or rw.bondKind or rw.relationQuadrant or rw.isEstranged ~= nil then
                    hasBond = true
                end
                if r.effects ~= nil or r.action ~= nil or r["goto"] ~= nil then
                    hasEffectsOrAction = true
                end
                for li = 1, #(r.lines or {}) do
                    checkLineHygiene(r.lines[li], storyID .. ":" .. cPath .. "->" .. tostring(r.id), issues)
                end
                if type(r.choices) == "table" and #r.choices > 0 then
                    walk(r.choices, depth + 1, cPath .. "->" .. tostring(r.id))
                end
            end
        end
    end

    walk(s.choices, 1, "root")
    if type(s.endings) == "table" then
        for eid, endDef in pairs(s.endings) do
            if type(endDef) == "table" and endDef.performance ~= nil then
                checkPerformanceField(endDef.performance, storyID .. ".ending:" .. tostring(eid) .. ".performance", issues)
            end
        end
    end

    local score = 100
    if lowChoiceBranches > 0 then
        score = score - (lowChoiceBranches * 30)
        deficits[#deficits + 1] = "low_choice_branches(" .. tostring(lowChoiceBranches) .. ")"
    end
    if missingBias > 0 then
        score = score - (missingBias * 15)
        deficits[#deficits + 1] = "missing_ai_bias(" .. tostring(missingBias) .. ")"
    end
    if missingSay > 0 then
        score = score - (missingSay * 20)
        deficits[#deficits + 1] = "missing_say(" .. tostring(missingSay) .. ")"
    end
    if maxDepthReached < 2 then
        score = score - 15
        deficits[#deficits + 1] = "single_turn_only"
    end
    if not hasBond then
        score = score - 10
        deficits[#deficits + 1] = "no_bond_or_quadrant_awareness"
    end
    if not hasEffectsOrAction then
        score = score - 15
        deficits[#deficits + 1] = "no_systemic_effects_or_actions"
    end
    if #openVariants < 2 then
        score = score - 10
        deficits[#deficits + 1] = "single_opening_variant"
    end
    if singleSayRootChoices > 0 then
        score = score - math.min(10, singleSayRootChoices * 2)
        deficits[#deficits + 1] = "single_say_root_choices(" .. tostring(singleSayRootChoices) .. ")"
    end
    if score < 0 then score = 0 end

    return {
        id = storyID,
        kind = "story",
        owner = s.owner or "unknown",
        score = score,
        maxDepthReached = maxDepthReached,
        totalChoices = totalChoices,
        openingVariants = #openVariants,
        hasBond = hasBond,
        hasEffectsOrAction = hasEffectsOrAction,
        deficits = deficits,
        issues = issues,
    }
end
