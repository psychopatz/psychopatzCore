-- TopicRegistry_Register: spec validation and TopicRegistry.Register.
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local ConvoEngine = PsychopatzCore.ConvoEngine
local SemanticRegistry = ConvoEngine.NLU and ConvoEngine.NLU.Registry
local TopicRegistry = ConvoEngine.TopicRegistry
local Internal = TopicRegistry.Internal
local cleanString = Internal.CleanString
local normalizeSet = Internal.NormalizeSet
local normalizeAlias = Internal.NormalizeAlias
local recordConflict = Internal.RecordConflict
local indexAdd = Internal.IndexAdd
local indexRemoveTopic = Internal.IndexRemoveTopic
local ALLOWED_SPEC_KEYS = Internal.AllowedSpecKeys

local function validateSpec(spec)
    local id = type(spec) == "table" and tostring(spec.id or "<missing>") or "<non-table>"
    local owner = type(spec) == "table" and tostring(spec.owner or "core") or "unknown"
    local function fail(reason)
        if print then
            print("[PsychopatzCore][TopicRegistry][ERROR] register_failed owner=" .. owner
                .. " id=" .. id .. " reason=" .. tostring(reason))
        end
        return false, reason
    end
    if type(spec) ~= "table" then return fail("topic_spec_required") end
    if not cleanString(spec.id) then return fail("topic_id_required") end
    if spec.utterances ~= nil and type(spec.utterances) ~= "table" then
        return fail("topic_utterances_must_be_table")
    end
    if spec.keywords ~= nil and type(spec.keywords) ~= "table" then
        return fail("topic_keywords_must_be_table")
    end
    if spec.handler ~= nil and type(spec.handler) ~= "function" then
        return fail("topic_handler_must_be_function")
    end
    if spec.when ~= nil and type(spec.when) ~= "function" then
        return fail("topic_when_must_be_function")
    end
    if spec.choice ~= nil and type(spec.choice) ~= "table" then
        return fail("topic_choice_must_be_table")
    end
    if spec.nodes ~= nil and type(spec.nodes) ~= "table" then
        return fail("topic_nodes_must_be_table")
    end
    for key in pairs(spec) do
        if not ALLOWED_SPEC_KEYS[key] then
            if print then
                print("[PsychopatzCore][TopicRegistry][WARN] unknown_spec_key owner=" .. owner
                    .. " id=" .. id .. " key=" .. tostring(key))
            end
        end
    end
    return true
end

function TopicRegistry.Register(spec)
    local valid, validErr = validateSpec(spec)
    if not valid then return false, validErr end
    local id = cleanString(spec.id)
    local owner = tostring(spec.owner or "core")

    local existing = TopicRegistry.Topics[id]
    if existing then
        if tostring(existing.owner or "") ~= owner then
            recordConflict("topic", id, existing.owner, owner)
        end
        indexRemoveTopic(existing)
    end

    local intent = cleanString(spec.intent) or "QUESTION"
    local speechAct = cleanString(spec.speechAct) or intent
    local topic = cleanString(spec.topic) or id
    local subject = cleanString(spec.subject)
    local factClass = cleanString(spec.factClass)
    local priority = tonumber(spec.priority) or 95
    local conceptID = cleanString(spec.concept)
    local patternID = cleanString(spec.patternID)
    local lane = (spec.lane == "scene" or spec.lane == "beat") and spec.lane or "interactive"

    local normalizedUtterances = {}
    local rawUtterances = type(spec.utterances) == "table" and spec.utterances or {}
    local seenUtt = {}
    for i = 1, #rawUtterances do
        local norm = normalizeAlias(rawUtterances[i])
        if norm ~= "" and not seenUtt[norm] then
            seenUtt[norm] = true
            normalizedUtterances[#normalizedUtterances + 1] = norm
        end
    end

    local registeredConceptID = conceptID
    local registeredPatternID = patternID
    local semReg = (ConvoEngine.NLU and ConvoEngine.NLU.Registry) or SemanticRegistry
    if #normalizedUtterances > 0 and semReg then
        if conceptID then
            semReg.ExtendConcept(conceptID, normalizedUtterances, owner, {
                priority = priority,
                kind = spec.conceptKind or "intent",
            })
        else
            registeredConceptID = "concept.topic." .. id
            semReg.RegisterConcept({
                id = registeredConceptID,
                aliases = normalizedUtterances,
                priority = priority,
                kind = spec.conceptKind or "intent",
                owner = owner,
            })
        end
        if not registeredPatternID then
            registeredPatternID = "pattern.topic." .. id
        end
        semReg.RegisterPattern({
            id = registeredPatternID,
            owner = owner,
            priority = priority,
            capabilitiesRequired = type(spec.patternCapabilities) == "table" and spec.patternCapabilities or nil,
            match = { { concept = registeredConceptID } },
            emit = {
                intent = intent,
                speechAct = speechAct,
                topic = topic,
                subject = subject,
                factClass = factClass,
            },
        })
    end

    local registeredPrefixPatternID = nil
    local rawPrefixUtterances = type(spec.prefixUtterances) == "table" and spec.prefixUtterances or {}
    local normalizedPrefixes = {}
    local seenPref = {}
    for i = 1, #rawPrefixUtterances do
        local norm = normalizeAlias(rawPrefixUtterances[i])
        if norm ~= "" and not seenPref[norm] then
            seenPref[norm] = true
            normalizedPrefixes[#normalizedPrefixes + 1] = norm
        end
    end
    if #normalizedPrefixes > 0 and semReg then
        local prefixConceptID = "concept.topic.prefix." .. id
        registeredPrefixPatternID = "pattern.topic.prefix." .. id
        semReg.RegisterConcept({
            id = prefixConceptID,
            aliases = normalizedPrefixes,
            priority = priority + 1,
            kind = spec.conceptKind or "intent",
            owner = owner,
        })
        semReg.RegisterPattern({
            id = registeredPrefixPatternID,
            owner = owner,
            priority = priority + 5,
            confidence = 0.92,
            capabilitiesRequired = type(spec.patternCapabilities) == "table" and spec.patternCapabilities or nil,
            match = {
                { concept = prefixConceptID },
                { kind = "any_phrase", capture = "itemQuery", minTokens = 1, maxTokens = 6, allowVerbForms = true },
            },
            emit = {
                intent = intent,
                speechAct = speechAct,
                topic = topic,
                subject = subject,
                factClass = factClass,
                slots = { itemQuery = "$capture.itemQuery.text" },
            },
        })
    end

    local choiceSpec = nil
    if type(spec.choice) == "table" then
        choiceSpec = {}
        for k, v in pairs(spec.choice) do choiceSpec[k] = v end
        choiceSpec.id = cleanString(choiceSpec.id) or id
        if not choiceSpec.opensHub then
            choiceSpec.utterance = cleanString(choiceSpec.utterance)
                or cleanString(rawUtterances[1])
                or cleanString(choiceSpec.label)
                or cleanString(choiceSpec.text)
        else
            choiceSpec.utterance = nil
        end
        choiceSpec.text = cleanString(choiceSpec.text) or cleanString(choiceSpec.label) or choiceSpec.utterance
        choiceSpec.label = cleanString(choiceSpec.label) or choiceSpec.text
        choiceSpec.order = tonumber(choiceSpec.order) or 50
    end

    local keywords = {}
    if type(spec.keywords) == "table" then
        local seenKw = {}
        for i = 1, #spec.keywords do
            local kw = string.lower(cleanString(spec.keywords[i]) or "")
            if kw ~= "" and not seenKw[kw] then
                seenKw[kw] = true
                keywords[#keywords + 1] = kw
            end
        end
    end

    local suggestPhrase = (choiceSpec and choiceSpec.utterance) or cleanString(rawUtterances[1])

    local record = {
        schemaVersion = tonumber(spec.schemaVersion) or TopicRegistry.SCHEMA_VERSION,
        id = id,
        owner = owner,
        intent = intent,
        speechAct = speechAct,
        topic = topic,
        subject = subject,
        factClass = factClass,
        priority = priority,
        branch = cleanString(spec.branch),
        lane = lane,
        sceneLock = spec.sceneLock,
        conceptID = registeredConceptID,
        patternID = registeredPatternID,
        utterances = normalizedUtterances,
        rawUtterances = rawUtterances,
        keywords = keywords,
        suggest = spec.suggest ~= false,
        suggestPhrase = suggestPhrase,
        choice = choiceSpec,
        roles = normalizeSet(spec.roles),
        excludeRoles = normalizeSet(spec.excludeRoles),
        modes = normalizeSet(spec.modes),
        capabilities = normalizeSet(spec.capabilities),
        gates = type(spec.gates) == "table" and spec.gates or nil,
        when = type(spec.when) == "function" and spec.when or nil,
        onBlocked = spec.onBlocked,
        handler = type(spec.handler) == "function" and spec.handler or nil,
        pool = cleanString(spec.pool),
        storyID = cleanString(spec.storyID),
        fallback = type(spec.fallback) == "string" and spec.fallback or nil,
        nodes = type(spec.nodes) == "table" and spec.nodes or nil,
        entryNode = cleanString(spec.entryNode),
        choiceRepeat = type(spec.choiceRepeat) == "table" and spec.choiceRepeat or nil,
        knowledgeFacet = cleanString(spec.knowledgeFacet),
        band = cleanString(spec.band) or (choiceSpec and cleanString(choiceSpec.band)) or nil,
        archetypes = normalizeSet(spec.archetypes),
        factionTypes = normalizeSet(spec.factionTypes),
        tags = normalizeSet(spec.tags),
        surfaces = normalizeSet(spec.surfaces),
        semanticKey = cleanString(spec.semanticKey) or (choiceSpec and cleanString(choiceSpec.semanticKey)) or nil,
        salience = tonumber(spec.salience) or (choiceSpec and tonumber(choiceSpec.salience)) or 50,
        opensHub = cleanString(spec.opensHub) or (choiceSpec and cleanString(choiceSpec.opensHub)) or nil,
        parentHub = cleanString(spec.parentHub) or (choiceSpec and cleanString(choiceSpec.parentHub)) or nil,
        autoHideWhenEmpty = spec.autoHideWhenEmpty ~= false,
        autoExitWhenEmpty = spec.autoExitWhenEmpty ~= false,
    }

    TopicRegistry.Topics[id] = record
    TopicRegistry.ByOwner[owner] = TopicRegistry.ByOwner[owner] or {}
    TopicRegistry.ByOwner[owner][id] = record

    indexAdd("topic", topic, owner, id)
    if subject then indexAdd("subject", subject, owner, id) end
    if registeredPatternID then indexAdd("pattern", registeredPatternID, owner, id) end
    if registeredPrefixPatternID then indexAdd("pattern", registeredPrefixPatternID, owner, id) end
    if factClass then indexAdd("topic", factClass, owner, id) end
    TopicRegistry.Revision = (tonumber(TopicRegistry.Revision) or 0) + 1

    return true, record
end

function TopicRegistry.RegisterHub(id, spec)
    id = cleanString(id)
    if not id or type(spec) ~= "table" then return false, "invalid_hub_spec" end
    local hubID = cleanString(spec.hubID) or id
    local label = cleanString(spec.label) or cleanString(spec.text) or hubID
    local merged = {
        id = id,
        owner = spec.owner or "core",
        intent = spec.intent or "QUESTION",
        speechAct = spec.speechAct or "QUESTION",
        topic = spec.topic or id,
        priority = tonumber(spec.priority) or 60,
        suggest = false,
        opensHub = hubID,
        parentHub = spec.parentHub,
        autoHideWhenEmpty = spec.autoHideWhenEmpty ~= false,
        autoExitWhenEmpty = spec.autoExitWhenEmpty ~= false,
        roles = spec.roles,
        excludeRoles = spec.excludeRoles,
        modes = spec.modes,
        surfaces = spec.surfaces,
        band = spec.band or "utility",
        salience = tonumber(spec.salience) or 45,
        semanticKey = spec.semanticKey or ("HUB:" .. hubID),
        when = spec.when,
        choice = {
            id = spec.choiceID or id,
            label = label,
            text = label,
            order = tonumber(spec.order) or 70,
            variant = spec.variant or "quiet",
            opensHub = hubID,
            parentHub = spec.parentHub,
            log = false,
            commitThroughPipeline = false,
            noDefaultResponse = true,
            kind = "ui_utility",
        },
    }
    return TopicRegistry.Register(merged)
end
