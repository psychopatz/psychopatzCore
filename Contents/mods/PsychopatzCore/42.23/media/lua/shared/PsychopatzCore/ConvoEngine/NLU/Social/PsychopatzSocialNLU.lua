-- Shared portable social NLU concepts and patterns owned by PsychopatzCore.
-- Used identically by ProjectHoomans, DynamicTrading (standalone & expanded),
-- and any future adopter mod so insults, profanity, threats, apologies,
-- compliments, thanks, complaints, and self-reflection work everywhere.
-- Kahlua2 / Lua 5.1 safe.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Semantic = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
local Registry = Semantic.Registry

local SocialNLU = PsychopatzCore.ConvoEngine.SocialNLU or {}
PsychopatzCore.ConvoEngine.SocialNLU = SocialNLU

SocialNLU.VERSION = 1
SocialNLU.OWNER = "PsychopatzCore"

local function registerConcept(id, aliases, priority)
    if type(Registry.ExtendConcept) == "function" and Registry.GetConcept(id) then
        return Registry.ExtendConcept(id, aliases, SocialNLU.OWNER, {
            priority = priority or 0,
            metadata = { domain = "social" },
        })
    end
    return Registry.RegisterConcept({
        id = id,
        aliases = aliases,
        priority = priority or 0,
        owner = SocialNLU.OWNER,
        metadata = { domain = "social" },
    })
end

local function registerSpeechAct(id)
    return Registry.RegisterSpeechAct({
        id = id,
        owner = SocialNLU.OWNER,
        metadata = { domain = "social" },
    })
end

local function registerPattern(id, match, emit, confidence, priority, options)
    local def = {
        id = id,
        match = match,
        emit = emit,
        confidence = confidence,
        priority = priority or 0,
        owner = SocialNLU.OWNER,
    }
    for k, v in pairs(type(options) == "table" and options or {}) do
        def[k] = v
    end
    return Registry.RegisterPattern(def)
end

local function directedEmit(speechAct, intensity, valence, affiliative)
    return {
        intent = speechAct,
        speechAct = speechAct,
        subject = "RECIPIENT",
        modifiers = { directed = true },
        emotionalState = {
            valence = valence or "negative",
            intensity = intensity or "moderate",
        },
        socialContext = {
            directed = true,
            hostility = (valence == "negative") and (intensity or "moderate") or nil,
            affiliative = affiliative == true or nil,
        },
    }
end

local function registerDirectedPattern(id, match, speechAct, intensity, valence, confidence, priority, affiliative)
    local fullMatch = {}
    for i = 1, #match do fullMatch[i] = match[i] end
    fullMatch[#fullMatch + 1] = {
        kind = "any_phrase",
        minTokens = 1,
        maxTokens = 8,
        allowVerbForms = true,
        optional = true,
    }
    return registerPattern(id, fullMatch, directedEmit(speechAct, intensity, valence, affiliative), confidence, priority)
end

local function literalPattern(words)
    local out = {}
    for i = 1, #words do out[i] = { kind = "literal", value = words[i] } end
    return out
end

local COMPLIMENT_INTENSIFIERS = { "really", "so", "very" }
local COMPLIMENT_PREFIXES = {
    { id = "you_look", words = { "you", "look" } },
    { id = "you_are", words = { "you", "are" } },
    { id = "youre", words = { "you're" } },
    { id = "you_seem", words = { "you", "seem" } },
    { id = "i_think_you_look", words = { "i", "think", "you", "look" } },
    { id = "i_think_you_are", words = { "i", "think", "you", "are" } },
    { id = "i_think_youre", words = { "i", "think", "you're" } },
}

local RELATIONSHIP_STATUS_QUESTIONS = {
    { id = "single", words = { "are", "you", "single" } },
    { id = "still_single", words = { "are", "you", "still", "single" } },
    { id = "single_right_now", words = { "are", "you", "single", "right", "now" } },
    { id = "taken", words = { "are", "you", "taken" } },
    { id = "seeing_anyone", words = { "are", "you", "seeing", "anyone" } },
    { id = "seeing_anybody", words = { "are", "you", "seeing", "anybody" } },
    { id = "seeing_someone", words = { "are", "you", "seeing", "someone" } },
    { id = "dating_anyone", words = { "are", "you", "dating", "anyone" } },
    { id = "dating_someone", words = { "are", "you", "dating", "someone" } },
    { id = "with_someone", words = { "are", "you", "with", "someone" } },
    { id = "already_with_someone", words = { "are", "you", "already", "with", "someone" } },
    { id = "relationship", words = { "are", "you", "in", "a", "relationship" } },
    { id = "relationship_now", words = { "are", "you", "in", "a", "relationship", "right", "now" } },
    { id = "married", words = { "are", "you", "married" } },
    { id = "have_partner", words = { "do", "you", "have", "a", "partner" } },
    { id = "have_boyfriend", words = { "do", "you", "have", "a", "boyfriend" } },
    { id = "have_girlfriend", words = { "do", "you", "have", "a", "girlfriend" } },
    { id = "have_spouse", words = { "do", "you", "have", "a", "spouse" } },
    { id = "have_someone", words = { "do", "you", "have", "someone" } },
    { id = "wondering_are_single", words = { "i", "was", "wondering", "if", "you", "are", "single" } },
    { id = "wondering_youre_single", words = { "i", "was", "wondering", "if", "you're", "single" } },
    { id = "ask_are_single", words = { "can", "i", "ask", "if", "you", "are", "single" } },
    { id = "ask_youre_single", words = { "can", "i", "ask", "if", "you're", "single" } },
    { id = "someone_in_your_life", words = { "is", "there", "someone", "in", "your", "life" } },
}

local function registerCompliments()
    local emit = directedEmit("COMPLIMENT", "mild", "positive", true)
    for _, p in ipairs(COMPLIMENT_PREFIXES) do
        local m = literalPattern(p.words)
        m[#m + 1] = { kind = "concept", id = "COMPLIMENT_ADJECTIVE" }
        registerPattern("core.social.compliment_" .. p.id, m, emit, 0.98, 118)
        for _, intens in ipairs(COMPLIMENT_INTENSIFIERS) do
            local mi = literalPattern(p.words)
            mi[#mi + 1] = { kind = "literal", value = intens }
            mi[#mi + 1] = { kind = "concept", id = "COMPLIMENT_ADJECTIVE" }
            registerPattern("core.social.compliment_" .. p.id .. "_" .. intens, mi, emit, 0.98, 117)
        end
    end
    for _, spec in ipairs({
        { id = "you_have_feature", words = { "you", "have" }, article = true, pri = 116 },
        { id = "you_got_feature", words = { "you", "got" }, article = true, pri = 119 },
        { id = "i_like_your_adjective_feature", words = { "i", "like", "your" }, article = false, pri = 116 },
    }) do
        local m = literalPattern(spec.words)
        m[#m + 1] = { kind = "concept", id = "COMPLIMENT_ADJECTIVE" }
        m[#m + 1] = { kind = "concept", id = "COMPLIMENT_FEATURE" }
        registerPattern("core.social.compliment_" .. spec.id, m, emit, 0.97, spec.pri)
        for _, intens in ipairs(COMPLIMENT_INTENSIFIERS) do
            local mi = literalPattern(spec.words)
            mi[#mi + 1] = { kind = "literal", value = intens }
            mi[#mi + 1] = { kind = "concept", id = "COMPLIMENT_ADJECTIVE" }
            mi[#mi + 1] = { kind = "concept", id = "COMPLIMENT_FEATURE" }
            registerPattern("core.social.compliment_" .. spec.id .. "_" .. intens, mi, emit, 0.97, spec.pri - 1)
        end
        if spec.article then
            for _, art in ipairs({ "a", "an" }) do
                local ma = literalPattern(spec.words)
                ma[#ma + 1] = { kind = "literal", value = art }
                ma[#ma + 1] = { kind = "concept", id = "COMPLIMENT_ADJECTIVE" }
                ma[#ma + 1] = { kind = "concept", id = "COMPLIMENT_FEATURE" }
                registerPattern("core.social.compliment_" .. spec.id .. "_" .. art, ma, emit, 0.97, spec.pri - 1)
            end
        end
    end
    for _, p in ipairs({
        { id = "i_like_your_feature", words = { "i", "like", "your" } },
        { id = "i_really_like_your_feature", words = { "i", "really", "like", "your" } },
    }) do
        local m = literalPattern(p.words)
        m[#m + 1] = { kind = "concept", id = "COMPLIMENT_FEATURE" }
        registerPattern("core.social.compliment_" .. p.id, m, emit, 0.97, 116)
    end
    registerPattern("core.social.compliment_adjective_feature", {
        { kind = "concept", id = "COMPLIMENT_ADJECTIVE" },
        { kind = "concept", id = "COMPLIMENT_FEATURE" },
    }, emit, 0.97, 114)
    for _, det in ipairs({ "your", "that" }) do
        for _, cop in ipairs({ "is", "looks" }) do
            registerPattern("core.social.compliment_" .. det .. "_" .. cop .. "_feature", {
                { kind = "literal", value = det },
                { kind = "concept", id = "COMPLIMENT_FEATURE" },
                { kind = "literal", value = cop },
                { kind = "concept", id = "COMPLIMENT_ADJECTIVE" },
            }, emit, 0.97, 115)
        end
    end
end

function SocialNLU.Register(force)
    if SocialNLU.registered and not force and SocialNLU.registryRevision == Registry.GetRevision() then
        return true, SocialNLU.registryRevision
    end
    for _, act in ipairs({
        "INSULT", "HATE_SPEECH", "HOSTILE_REMARK", "THREATEN", "SELF_REFLECTION",
        "SWEAR_VENT", "COMPLIMENT", "COMPLAIN", "APOLOGIZE", "THANK", "FAREWELL",
        "FLIRT", "COMFORT", "JOKE", "BRAG", "MOCK", "CONFESS", "OFFER",
        "EXPRESS_LOVE", "MISS_YOU", "AGREE",
    }) do
        registerSpeechAct(act)
    end

    registerConcept("INSULT", {
        "fuck you", "fuck u", "f u", "f*ck you", "f**k you", "f*** you",
        "f***k you", "fuck-you", "screw you", "screw u", "you suck",
        "you are useless", "you're useless", "you idiot", "idiot",
        "you jerk", "jerk", "asshole", "you asshole", "you're an asshole",
        "you are an asshole", "bastard", "you bastard", "bitch",
        "you bitch", "moron", "you moron", "stupid", "you are stupid",
        "you're stupid", "dumb", "you are dumb", "you're dumb", "pathetic",
        "you are pathetic", "you're pathetic", "worthless", "you are worthless",
        "you're worthless", "loser", "you are a loser", "you're a loser",
        "dumbass", "jackass", "dickhead", "asshat", "dipshit", "prick",
        "twat", "wanker", "cunt", "douchebag", "fuckface", "fucker",
        "motherfucker", "piece of shit", "you piece of shit", "son of a bitch",
        "you son of a bitch", "fucking idiot", "you fucking idiot",
        "fucking moron", "you fucking moron", "fucking asshole",
        "you fucking asshole", "crook", "you're a crook", "you are a crook",
        "scammer", "ripoff", "rip off", "your prices are garbage",
        "prices are garbage", "thief", "you're a thief", "you are a thief",
    }, 3)
    registerConcept("HOSTILE_REMARK", {
        "shut up", "shut the fuck up", "fuck off", "get lost", "back off",
        "leave me alone", "don't come closer", "go away",
        "go to hell", "piss off", "screw off", "go fuck yourself",
        "get the fuck out", "leave me the fuck alone", "shut your mouth",
        "shut your fucking mouth", "stop talking to me", "i hate you",
        "i hate your guts", "get away from me",
    }, 2)
    registerConcept("PROFANITY", {
        "fuck", "f*ck", "f**k", "f***", "f***k", "f*****", "fuckin",
        "fucking", "fucked", "shit", "sh*t", "s**t", "shitty", "bullshit",
        "bullsh*t", "horseshit", "damn", "dammit", "goddamn", "hell",
        "crap", "ass", "arse", "piss", "pissed", "pissing", "cock",
    }, 1)
    registerConcept("THREATEN", {
        "i will kill you", "i'll kill you", "i am going to kill you",
        "i'm going to kill you", "you are going to die", "you're going to die",
        "i will shoot you", "i'll shoot you", "ill shoot you",
        "i am going to shoot you", "i'm going to shoot you", "im gonna shoot you",
        "i will hurt you", "i'll hurt you", "i will drop you", "i'll drop you",
    }, 4)
    registerConcept("FAREWELL", {
        "gotta run", "have to run", "gotta go", "have to go",
        "gotta head out", "have to head out", "i should get going",
        "catch you later", "see you around", "stay safe", "take care out there",
    }, 3)
    registerConcept("APOLOGIZE", {
        "sorry", "i'm sorry", "i am sorry", "my bad", "my apologies",
        "i apologize", "forgive me", "didn't mean that", "didnt mean that",
        "sorry about that", "sorry for that",
    }, 3)
    registerConcept("DEESCALATE_TAIL", {
        "backing off", "i'm backing off", "im backing off", "no trouble",
        "i mean no harm", "mean no harm", "my mistake", "about that",
        "man", "pal", "take it easy",
    }, 2)
    registerConcept("THANK", {
        "thanks", "thank you", "thank u", "thx", "appreciate it",
        "i appreciate it", "much appreciated", "cheers",
    }, 3)
    registerConcept("DEATH_OUTCOME", { "die", "dead" }, 4)
    registerConcept("NEGATIVE_ASSESSMENT", { "bad", "awful", "terrible", "horrible" }, 3)
    registerConcept("SELF_BLAME", {
        "my fault", "it was my fault", "i messed up", "i screwed up",
        "i made a mistake", "i'm to blame", "i am to blame",
    }, 4)
    registerConcept("COMPLIMENT_ADJECTIVE", {
        "amazing", "beautiful", "cute", "gorgeous", "great", "handsome",
        "kind", "lovely", "nice", "pretty", "sweet", "wonderful",
    }, 3)
    registerConcept("COMPLIMENT_FEATURE", {
        "appearance", "attire", "boots", "blouse", "clothes",
        "coat", "dress", "eyes", "hair", "hat", "jacket", "jeans",
        "look", "outfit", "pants", "shirt", "shoes", "skirt", "smile", "style",
        "suit", "uniform", "voice",
    }, 2)
    registerConcept("FLIRT_PHRASE", {
        "you're cute", "you are cute", "you're pretty cute", "you are pretty cute",
        "pretty cute", "so cute", "really cute", "looking pretty cute",
        "looking good", "lookin good", "good looking", "miss your face",
        "missed your face", "sweetheart", "handsome stranger", "you're handsome",
        "you are handsome", "you're gorgeous", "you are gorgeous",
        "you're charming", "you are charming", "really charming", "very charming",
        "so charming", "buy you a drink", "date me", "come here often",
        "best looking survivor", "easy on the eyes", "my favorite person",
    }, 3)
    registerConcept("COMFORT_PHRASE", {
        "it's gonna be okay", "its gonna be okay", "it'll be okay", "it will be okay",
        "hang in there", "you're safe now", "you are safe now", "i got your back",
        "i've got your back", "don't worry", "dont worry", "we'll make it",
        "we will make it", "we'll get through this", "we will get through this",
        "i'm here for you", "im here for you", "take a breather",
        "you're doing great", "you are doing great",
    }, 3)
    registerConcept("JOKE_PHRASE", {
        "tell me a joke", "want to hear a joke", "wanna hear a joke",
        "hear a joke", "here's a joke", "heres a joke", "got a joke",
        "heard a good one", "knock knock", "funny story",
        "just messing with you", "just teasing", "lighten up", "cheer up",
        "at least the rent is free", "no more taxes", "no more mondays",
    }, 3)
    registerConcept("BRAG_PHRASE", {
        "i cleared a whole horde", "i took down a horde", "i took down",
        "i cleared out", "i wiped out", "by myself", "single-handedly",
        "nobody does it better", "best survivor around", "i'm unstoppable",
        "im unstoppable", "i handled it myself", "easy work for me",
        "look what i pulled off", "didn't even break a sweat",
    }, 3)
    registerConcept("MOCK_PHRASE", {
        "nice try", "pathetic effort", "is that all you got", "you call that",
        "what a joke", "look at you", "haha yeah right", "keep dreaming",
    }, 2)
    registerConcept("CONFESS_PHRASE", {
        "i have to admit", "i need to confess", "i have to confess",
        "i gotta confess", "i gotta admit", "truth is i messed up",
        "i lied earlier", "i wasn't honest", "i wasnt honest", "i hid something",
        "i owe you the truth", "to be honest i screwed up",
    }, 3)
    registerConcept("EXPRESS_LOVE_PHRASE", {
        "i love you", "love you", "love ya", "i love ya", "i love u", "love u",
        "i love you too", "love you too", "love ya too", "i love u too",
        "i love you so much", "love you so much", "i really love you",
        "i adore you", "you mean the world to me", "you mean everything to me",
        "always love you", "i will always love you", "i'll always love you",
    }, 4)
    registerConcept("MISS_YOU_PHRASE", {
        "i missed you", "i miss you", "missed you", "miss you",
        "i missed you so much", "missed you so much", "really missed you",
        "i really missed you", "glad you're still alive", "glad youre still alive",
        "so glad you're alive", "so glad youre alive", "glad you made it back",
        "thought i lost you", "i thought i lost you", "thought we lost you",
        "good to have you back", "glad you're back", "glad youre back",
    }, 4)
    registerConcept("AFFECTION_SAFE_LEAD", {
        "hey", "hon", "honey", "babe", "baby", "mom", "dad", "mama", "papa",
        "sis", "bro", "sweetheart", "darling", "listen", "just",
        "really", "so", "god", "oh", "and",
    }, 1)
    registerConcept("NEGATE_AFFECTION_LEAD", {
        "don't", "dont", "do not", "never", "didn't", "didnt", "did not",
        "stop saying", "stop say", "quit saying", "quit say", "don't say", "dont say",
    }, 4)

    registerCompliments()

    local relStatusEmit = {
        intent = "QUESTION", speechAct = "QUESTION", subject = "RELATIONSHIP_STATUS",
        modifiers = { directed = true },
        socialContext = { directed = true, personalQuestion = true },
    }
    for _, q in ipairs(RELATIONSHIP_STATUS_QUESTIONS) do
        registerPattern("core.social.relationship_status_" .. q.id, literalPattern(q.words), relStatusEmit, 0.99, 150)
    end

    local function selfEmit(refl)
        return {
            intent = "SELF_REFLECTION", speechAct = "SELF_REFLECTION", subject = "SELF",
            modifiers = { directed = false, selfDirected = true },
            emotionalState = { valence = "negative", intensity = "moderate" },
            socialContext = { directed = false, selfDirected = true, target = "SELF", reflectionType = refl },
        }
    end
    registerPattern("core.social.self_mockery_im", { { kind = "literal", value = "i'm" }, { kind = "literal", value = "an", optional = true }, { kind = "concept", id = "INSULT" } }, selfEmit("SELF_MOCKERY"), 0.98, 145)
    registerPattern("core.social.self_mockery_i_am", { { kind = "literal", value = "i" }, { kind = "literal", value = "am" }, { kind = "literal", value = "an", optional = true }, { kind = "concept", id = "INSULT" } }, selfEmit("SELF_MOCKERY"), 0.98, 145)
    registerPattern("core.social.self_mockery_im_plain", { { kind = "literal", value = "im" }, { kind = "literal", value = "an", optional = true }, { kind = "concept", id = "INSULT" } }, selfEmit("SELF_MOCKERY"), 0.98, 145)
    registerPattern("core.social.self_blame", { "@SELF_BLAME" }, selfEmit("SELF_BLAME"), 0.97, 145)

    local worldEmitHigh = {
        intent = "COMPLAIN", speechAct = "COMPLAIN", subject = "WORLD",
        modifiers = { directed = false, worldDirected = true },
        emotionalState = { valence = "negative", intensity = "high" },
        socialContext = { directed = false, worldDirected = true, target = "WORLD" },
        slots = { complaintTarget = { type = "TEXT", value = "$capture.worldSubject.text" } },
    }
    registerPattern("core.social.world_complaint_profanity_hate", {
        { kind = "literal", value = "i" }, { kind = "concept", id = "PROFANITY" },
        { kind = "literal", value = "hate" }, { kind = "literal", value = "this", optional = true },
        { kind = "any_phrase", capture = "worldSubject", minTokens = 1, maxTokens = 4 },
    }, worldEmitHigh, 0.98, 158)

    local worldEmitMod = {
        intent = "COMPLAIN", speechAct = "COMPLAIN", subject = "WORLD",
        modifiers = { directed = false, worldDirected = true },
        emotionalState = { valence = "negative", intensity = "moderate" },
        socialContext = { directed = false, worldDirected = true, target = "WORLD" },
        slots = { complaintTarget = { type = "TEXT", value = "$capture.worldSubject.text" } },
    }
    registerPattern("core.social.world_complaint_hate", {
        { kind = "literal", value = "i" }, { kind = "literal", value = "hate" },
        { kind = "literal", value = "this", optional = true },
        { kind = "any_phrase", capture = "worldSubject", minTokens = 1, maxTokens = 4 },
    }, worldEmitMod, 0.96, 157)

    local wishEmit = directedEmit("HOSTILE_REMARK", "high", "negative", false)
    wishEmit.socialContext.maliciousWish = true
    wishEmit.socialContext.threat = false
    registerPattern("core.social.malicious_wish_death", {
        { kind = "literal", value = "i" }, { kind = "literal", value = "hope" },
        { kind = "literal", value = "that", optional = true },
        { kind = "literal", value = "you" }, { kind = "concept", id = "DEATH_OUTCOME" },
    }, wishEmit, 0.98, 160)

    local negatedEmit = directedEmit("COMPLIMENT", "mild", "positive", true)
    negatedEmit.modifiers.negated = true
    negatedEmit.socialContext.negatedNegative = true
    registerPattern("core.social.negated_negative_youre", {
        { kind = "literal", value = "you're" }, { kind = "literal", value = "not" }, { kind = "concept", id = "NEGATIVE_ASSESSMENT" },
    }, negatedEmit, 0.98, 159)
    registerPattern("core.social.negated_negative_you_are", {
        { kind = "literal", value = "you" }, { kind = "literal", value = "are" }, { kind = "literal", value = "not" }, { kind = "concept", id = "NEGATIVE_ASSESSMENT" },
    }, negatedEmit, 0.98, 159)

    registerDirectedPattern("core.social.insult_you_are", {
        { kind = "literal", value = "you" }, { kind = "literal", value = "are" },
        { kind = "literal", value = "a", optional = true }, { kind = "literal", value = "an", optional = true },
        { kind = "concept", id = "INSULT" },
    }, "INSULT", "high", "negative", 0.98, 140)
    registerDirectedPattern("core.social.insult_youre", {
        { kind = "literal", value = "you're" },
        { kind = "literal", value = "a", optional = true }, { kind = "literal", value = "an", optional = true },
        { kind = "concept", id = "INSULT" },
    }, "INSULT", "high", "negative", 0.98, 140)
    registerDirectedPattern("core.social.insult_you", { { kind = "literal", value = "you" }, { kind = "concept", id = "INSULT" } }, "INSULT", "high", "negative", 0.97, 139)
    registerDirectedPattern("core.social.insult", { "@INSULT" }, "INSULT", "high", "negative", 0.96, 100)
    registerDirectedPattern("core.social.insult_prefixed", { { kind = "literal", value = "hey", optional = true }, { kind = "concept", id = "INSULT" } }, "INSULT", "high", "negative", 0.90, 90)
    registerDirectedPattern("core.social.hostile_remark", { "@HOSTILE_REMARK" }, "HOSTILE_REMARK", "high", "negative", 0.96, 100)
    registerDirectedPattern("core.social.hostile_remark_prefixed", { { kind = "literal", value = "hey", optional = true }, { kind = "concept", id = "HOSTILE_REMARK" } }, "HOSTILE_REMARK", "high", "negative", 0.90, 90)
    registerDirectedPattern("core.social.threaten", { "@THREATEN" }, "THREATEN", "critical", "negative", 0.97, 120)
    registerDirectedPattern("core.social.apologize", { "@APOLOGIZE" }, "APOLOGIZE", "mild", "positive", 0.95, 110, true)
    registerDirectedPattern("core.social.apologize_deescalate", {
        { kind = "literal", value = "easy", optional = true },
        { kind = "literal", value = "whoa", optional = true },
        { kind = "literal", value = "hey", optional = true },
        { kind = "concept", id = "APOLOGIZE" },
        { kind = "concept", id = "DEESCALATE_TAIL" },
    }, "APOLOGIZE", "mild", "positive", 0.96, 115, true)

    -- Offense-specific spoken apologies emitting extensions.apologyTopic
    local function registerApologyTopic(id, tailWords, topic)
        local m = {
            { kind = "concept", id = "APOLOGIZE" },
            { kind = "literal", value = "for", optional = true },
            { kind = "literal", value = "about", optional = true },
            { kind = "literal", value = "that", optional = true },
        }
        for i = 1, #tailWords do
            m[#m + 1] = { kind = "literal", value = tailWords[i] }
        end
        m[#m + 1] = { kind = "any_phrase", minTokens = 1, maxTokens = 5, allowVerbForms = true, optional = true }
        local em = directedEmit("APOLOGIZE", "mild", "positive", true)
        em.extensions = { apologyTopic = topic }
        em.slots = { apologyTopic = { type = "TEXT", value = topic } }
        registerPattern("core.social.apologize_topic_" .. id, m, em, 0.97, 122)
    end
    registerApologyTopic("hit_you", { "i", "hit", "you" }, "assault")
    registerApologyTopic("shooting_you", { "shooting", "you" }, "assault")
    registerApologyTopic("shot_you", { "i", "shot", "you" }, "assault")
    registerApologyTopic("hurt_you", { "i", "hurt", "you" }, "assault")
    registerApologyTopic("my_mouth", { "my", "mouth" }, "profanity")
    registerApologyTopic("snapped", { "i", "snapped" }, "profanity")
    registerApologyTopic("insulted", { "i", "insulted", "you" }, "profanity")
    registerApologyTopic("threatened", { "i", "threatened", "you" }, "threat")
    registerApologyTopic("threatening", { "threatening", "you" }, "threat")
    registerApologyTopic("wasting_time", { "wasting", "your", "time" }, "time_waster")
    registerApologyTopic("wasted_time", { "i", "wasted", "your", "time" }, "time_waster")
    registerApologyTopic("ripped_off", { "ripping", "you", "off" }, "ripoff")
    registerApologyTopic("abandoned", { "i", "abandoned", "you" }, "betrayal")

    -- Portable spoken gift offers (explicit item & generic selection)
    local function giftEmit(mode, isPeace)
        return {
            intent = "OFFER",
            speechAct = "OFFER",
            action = "GIFT",
            subject = "ITEM",
            object = mode == "explicit" and {
                text = "$capture.item.text",
                value = "$capture.item.text",
                quantity = "$capture.qty.text",
            } or nil,
            extensions = {
                giftOffer = {
                    mode = mode,
                    channel = "semantic",
                    isPeaceOffering = isPeace == true,
                },
            },
        }
    end
    local itemCap = { kind = "any_phrase", capture = "item", minTokens = 1, maxTokens = 5, allowVerbForms = false }
    local optQty = { kind = "literal", value = "some", optional = true }
    local optA = { kind = "literal", value = "a", optional = true }
    local optAn = { kind = "literal", value = "an", optional = true }
    local optThis = { kind = "literal", value = "this", optional = true }
    local optThese = { kind = "literal", value = "these", optional = true }

    local optForYou = {
        { kind = "literal", value = "for" },
        { kind = "literal", value = "you" },
    }
    local function registerGiftWithOptionalForYou(id, prefixTokens, pri)
        local mBase = {}
        local mForYou = {}
        for i = 1, #prefixTokens do
            mBase[#mBase + 1] = prefixTokens[i]
            mForYou[#mForYou + 1] = prefixTokens[i]
        end
        mBase[#mBase + 1] = itemCap
        mForYou[#mForYou + 1] = itemCap
        mForYou[#mForYou + 1] = optForYou[1]
        mForYou[#mForYou + 1] = optForYou[2]
        registerPattern(id .. "_for_you", mForYou, giftEmit("explicit", false), 0.97, pri + 2)
        registerPattern(id, mBase, giftEmit("explicit", false), 0.96, pri)
    end

    registerGiftWithOptionalForYou("core.social.gift_here_have", {
        { kind = "literal", value = "here" },
        { kind = "literal", value = "have" },
        optQty, optA, optAn, optThis, optThese,
    }, 134)
    registerGiftWithOptionalForYou("core.social.gift_heres", {
        { kind = "literal", value = "here's" },
        optQty, optA, optAn, optThis,
    }, 134)
    registerGiftWithOptionalForYou("core.social.gift_heres_plain", {
        { kind = "literal", value = "heres" },
        optQty, optA, optAn, optThis,
    }, 133)
    registerGiftWithOptionalForYou("core.social.gift_here_is", {
        { kind = "literal", value = "here" },
        { kind = "literal", value = "is" },
        optQty, optA, optAn, optThis,
    }, 134)
    registerPattern("core.social.gift_take_this_peace", {
        { kind = "literal", value = "take" },
        { kind = "literal", value = "this" },
        itemCap,
        { kind = "literal", value = "as" },
        { kind = "literal", value = "a", optional = true },
        { kind = "literal", value = "peace" },
        { kind = "literal", value = "offering" },
    }, giftEmit("explicit", true), 0.98, 138)
    registerGiftWithOptionalForYou("core.social.gift_take_this", {
        { kind = "literal", value = "take" },
        { kind = "literal", value = "this" },
    }, 132)
    registerGiftWithOptionalForYou("core.social.gift_have_some", {
        { kind = "literal", value = "have" },
        { kind = "literal", value = "some" },
    }, 131)
    registerPattern("core.social.gift_selection_have_gift", {
        { kind = "literal", value = "i" },
        { kind = "literal", value = "have" },
        { kind = "literal", value = "a", optional = true },
        { kind = "literal", value = "gift" },
        { kind = "literal", value = "for", optional = true },
        { kind = "literal", value = "you", optional = true },
    }, giftEmit("selection", false), 0.97, 136)
    registerPattern("core.social.gift_selection_peace_offering", {
        { kind = "literal", value = "i", optional = true },
        { kind = "literal", value = "have", optional = true },
        { kind = "literal", value = "take", optional = true },
        { kind = "literal", value = "a", optional = true },
        { kind = "literal", value = "peace" },
        { kind = "literal", value = "offering" },
        { kind = "literal", value = "for", optional = true },
        { kind = "literal", value = "you", optional = true },
    }, giftEmit("selection", true), 0.97, 137)
    local optLead = { kind = "any_phrase", minTokens = 1, maxTokens = 5, allowVerbForms = true, optional = true }
    registerDirectedPattern("core.social.thank", { "@THANK" }, "THANK", "mild", "positive", 0.95, 110, true)
    registerDirectedPattern("core.social.flirt", { optLead, "@FLIRT_PHRASE" }, "FLIRT", "moderate", "positive", 0.95, 130, true)
    registerDirectedPattern("core.social.comfort", { optLead, "@COMFORT_PHRASE" }, "COMFORT", "moderate", "positive", 0.96, 132, true)
    registerDirectedPattern("core.social.joke", { optLead, "@JOKE_PHRASE" }, "JOKE", "mild", "positive", 0.95, 128, true)
    registerDirectedPattern("core.social.brag", { optLead, "@BRAG_PHRASE" }, "BRAG", "mild", "neutral", 0.94, 120, false)
    registerDirectedPattern("core.social.mock", { "@MOCK_PHRASE" }, "MOCK", "moderate", "negative", 0.93, 108, false)
    registerDirectedPattern("core.social.confess", { optLead, "@CONFESS_PHRASE" }, "CONFESS", "moderate", "neutral", 0.95, 126, true)
    -- Negation guards outrank EXPRESS_LOVE / MISS_YOU so "i don't love you" /
    -- "never loved you" / "stop saying i love you" / "i don't miss you" never fire positive affection.
    local negAffEmit = directedEmit("HOSTILE_REMARK", "moderate", "negative", false)
    negAffEmit.modifiers.negated = true
    local optNegTail = { kind = "any_phrase", minTokens = 1, maxTokens = 6, allowVerbForms = true, optional = true }
    local cNegLead = { kind = "concept", id = "NEGATE_AFFECTION_LEAD" }
    local cLove = { kind = "concept", id = "EXPRESS_LOVE_PHRASE" }
    local cMiss = { kind = "concept", id = "MISS_YOU_PHRASE" }
    registerPattern("core.social.negated_express_love_direct", {
        cNegLead, cLove, optNegTail,
    }, negAffEmit, 0.99, 164)
    registerPattern("core.social.negated_express_love_stop_say", {
        { kind = "literal", value = "stop" }, { kind = "literal", value = "saying" }, cLove, optNegTail,
    }, negAffEmit, 0.99, 165)
    registerPattern("core.social.negated_express_love_quit_say", {
        { kind = "literal", value = "quit" }, { kind = "literal", value = "saying" }, cLove, optNegTail,
    }, negAffEmit, 0.99, 165)
    registerPattern("core.social.negated_express_love", {
        optLead, cNegLead, cLove, optNegTail,
    }, negAffEmit, 0.99, 162)
    registerPattern("core.social.negated_loved_you_direct", {
        cNegLead, { kind = "literal", value = "loved" }, { kind = "literal", value = "you" }, optNegTail,
    }, negAffEmit, 0.99, 164)
    registerPattern("core.social.negated_loved_you", {
        optLead, cNegLead,
        { kind = "literal", value = "loved" }, { kind = "literal", value = "you" }, optNegTail,
    }, negAffEmit, 0.99, 162)
    registerPattern("core.social.negated_miss_you_direct", {
        cNegLead, cMiss, optNegTail,
    }, negAffEmit, 0.99, 164)
    registerPattern("core.social.negated_miss_you", {
        optLead, cNegLead, cMiss, optNegTail,
    }, negAffEmit, 0.99, 162)
    local cSafeLead = { kind = "concept", id = "AFFECTION_SAFE_LEAD", optional = true }
    registerDirectedPattern("core.social.express_love", { cSafeLead, cLove }, "EXPRESS_LOVE", "strong", "positive", 0.98, 148, true)
    registerDirectedPattern("core.social.miss_you", { cSafeLead, cMiss }, "MISS_YOU", "moderate", "positive", 0.97, 146, true)
    registerPattern("core.social.farewell_casual", {
        { kind = "concept", id = "FAREWELL" },
        { kind = "any_phrase", minTokens = 1, maxTokens = 6, allowVerbForms = true, optional = true },
    }, {
        intent = "FAREWELL",
        speechAct = "FAREWELL",
        topic = "farewell",
    }, 0.95, 95)

    SocialNLU.registered = true
    SocialNLU.registryRevision = Registry.GetRevision()
    return true, SocialNLU.registryRevision
end

SocialNLU.Register()
return SocialNLU
