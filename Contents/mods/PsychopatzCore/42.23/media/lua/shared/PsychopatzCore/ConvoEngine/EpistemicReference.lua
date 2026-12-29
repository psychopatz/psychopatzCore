-- ConvoEngine: hand-written
-- Knowledge-gated actor name, universal Option A pronoun, ~35% natural vocative,
-- and ConversationGist token hydrator owned by PsychopatzCore.
-- Prevents epistemic name bleed across ProjectHoomans NPCs and DynamicTrading traders.
-- Kahlua2 / Lua 5.1 safe (zero hot-path closures, zero bare table.sort, 0 save bytes).

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Pronouns = require "PsychopatzCore/ConvoEngine/Pronouns"
local KinRoles = require "PsychopatzCore/ConvoEngine/EpistemicReference_KinRoles"

local Ref = PsychopatzCore.ConvoEngine.EpistemicReference or {}
PsychopatzCore.ConvoEngine.EpistemicReference = Ref

Ref.VERSION = 2
Ref._providers = Ref._providers or {}

local PLACEHOLDER_NAMES = {
    STRANGER = true, UNKNOWN = true, ["UNKNOWN SURVIVOR"] = true,
    ["UNKNOWN NPC"] = true, SURVIVOR = true, PLAYER = true, LOCAL = true,
}

local ROLE_LABELS = {
    guard = "guard", caravan_guard = "guard", soldier = "soldier",
    trader = "trader", merchant = "trader", merchant_trader = "trader",
    medic = "medic", doctor = "medic", bandit = "bandit", raider = "raider",
    looter = "looter", scavenger = "scavenger", scout = "scout", builder = "builder",
    farmer = "farmer", leader = "leader", colonist = "neighbor", companion = "partner",
    survivor = "survivor", neutral = "survivor",
}

local EMPHASIS_FEELINGS = { angry = true, disgust = true, afraid = true, grateful = true, flirty = true }
local EMPHASIS_INTENTS = {
    GREET = true, COMFORT = true, MISS_YOU = true, EXPRESS_LOVE = true,
    APOLOGIZE = true, THREATEN = true, HATE_SPEECH = true,
}

-- Reusable scratch actor descriptors (zero per-turn closure/table churn).
local _speakerScratch = {}
local _listenerScratch = {}
local _targetScratch = {}

local function hashText(text)
    local h = 5381
    local s = tostring(text or "")
    for i = 1, #s do
        h = ((h * 33) + string.byte(s, i)) % 2147483647
    end
    return h
end

local function normLower(v)
    if type(v) ~= "string" then return "" end
    return (string.gsub(string.gsub(string.lower(v), "^%s+", ""), "%s+$", ""))
end

local function isPlaceholderName(raw)
    if type(raw) ~= "string" then return true end
    local trimmed = (string.gsub(string.gsub(raw, "^%s+", ""), "%s+$", ""))
    if trimmed == "" then return true end
    return PLACEHOLDER_NAMES[string.upper(trimmed)] == true
end

function Ref.RegisterKnowsNameProvider(id, fn)
    id = tostring(id or "")
    if id == "" or type(fn) ~= "function" then return false end
    Ref._providers[id] = fn
    return true
end

function Ref.FirstTokenName(raw)
    if raw == nil then return nil end
    local s = (string.gsub(string.gsub(tostring(raw), "^%s+", ""), "%s+$", ""))
    if s == "" or PLACEHOLDER_NAMES[string.upper(s)] then return nil end
    local first = string.match(s, "^(%S+)")
    if not first or PLACEHOLDER_NAMES[string.upper(first)] then return nil end
    return first
end

function Ref.KnowsName(observer, target)
    if not observer or not target then return false end
    if observer == target then return true end
    if type(observer) == "table" and type(target) == "table"
        and observer.id ~= nil and tostring(observer.id) == tostring(target.id)
    then
        return true
    end
    for _, fn in pairs(Ref._providers) do
        local ok, known = pcall(fn, observer, target)
        if ok and known == true then return true end
    end
    if type(observer) == "table" and type(target) == "table" and target.id ~= nil then
        local tid = tostring(target.id)
        if type(observer.knownActors) == "table" and observer.knownActors[tid] == true then
            return true
        end
        local rels = type(observer.relationships) == "table" and observer.relationships or nil
        local rel = rels and rels[tid] or nil
        if type(rel) == "table" and rel.knowsName == true then return true end
    end
    return false
end

function Ref.NameFor(observer, target, opts)
    opts = type(opts) == "table" and opts or {}
    if Ref.KnowsName(observer, target) then
        local raw = type(target) == "table" and (target.name or target.displayName or target.fullName) or nil
        local clean = Ref.FirstTokenName(raw)
        if clean then return clean, true end
    end
    if opts.role == "reference" then
        return tostring(opts.unknownReference or "stranger"), false
    end
    return tostring(opts.unknownAddress or "friend"), false
end

function Ref.BuildTokens(observer, target, prefix, opts)
    opts = type(opts) == "table" and opts or {}
    prefix = tostring(prefix or "target")
    local name, known = Ref.NameFor(observer, target, opts)
    local p = Pronouns.Build(target, opts)
    local gender = (p.he_she == "she" and "female") or (p.he_she == "he" and "male") or "neutral"
    return {
        [prefix .. ".name"] = name,
        [prefix .. ".known"] = known and "true" or "false",
        [prefix .. ".he_she"] = p.he_she,
        [prefix .. ".him_her"] = p.him_her,
        [prefix .. ".his_her"] = p.his_her,
        [prefix .. ".his_hers"] = p.his_hers,
        [prefix .. ".himself_herself"] = p.himself_herself,
        [prefix .. ".is_are"] = p.is_are,
        [prefix .. ".was_were"] = p.was_were,
        [prefix .. ".gender"] = gender,
    }, known
end

local function pickRegisterVocative(ctx, roll)
    local reg = normLower(ctx.voiceRegister or "")
    local fam = normLower(ctx.feelingFamily or "baseline")
    local stance = normLower(ctx.stance or "neutral")
    local warmth = normLower(ctx.warmth or "steady")
    local bondClass = normLower(ctx.bondClass or "none")
    local padV = tonumber(ctx.padV) or 0

    if fam == "aversive" or stance == "negative" or padV <= -20 then
        if reg == "rough" then
            if normLower(ctx.profanityStyle or "") == "rough" and padV <= -55 then
                return (roll % 2 == 0) and "pal" or "chief"
            end
            return (roll % 2 == 0) and "pal" or "bud"
        end
        if reg == "tactical" then
            return (roll % 2 == 0) and "pal" or "stranger"
        end
        return (roll % 2 == 0) and "pal" or "stranger"
    end
    if bondClass == "friend" or stance == "positive" or warmth == "warm" then
        if reg == "mercantile" then return (roll % 2 == 0) and "friend" or "neighbor" end
        if reg == "rough" then return (roll % 2 == 0) and "buddy" or "pal" end
        return (roll % 2 == 0) and "friend" or "pal"
    end
    if reg == "mercantile" then return (roll % 2 == 0) and "friend" or "traveler" end
    if reg == "rough" then return (roll % 2 == 0) and "pal" or "stranger" end
    return (roll % 2 == 0) and "friend" or "stranger"
end

-- Computes dynamic, knowledge- & mood-aware {listener.vocative}:
--   * Known player name emitted on ~35% of normal turns (deterministic turn hash),
--     boosted to ~70% on high-emphasis emotional / greeting / comfort turns.
--   * Never emits robotic "Survivor"; falls back cleanly to bond/register/mood vocative.
function Ref.ComputeListenerVocative(ctx, listenerName, nameKnown, existingVocative)
    ctx = type(ctx) == "table" and ctx or {}
    local actorID = tostring(ctx.actorID or ctx.npcID or "npc")
    local turn = tonumber(ctx.turnCount or ctx.turnIndex) or 0
    local salt = tostring(ctx.vocativeSalt or ctx.seed or "")
    local roll = hashText(actorID .. "|voc|" .. tostring(turn) .. "|" .. salt) % 100

    local fam = normLower(ctx.feelingFamily or "baseline")
    local feeling = normLower(ctx.feeling or "calm")
    local inten = normLower(ctx.feelingIntensity or "mild")
    local intent = string.upper(tostring(ctx.intent or ctx.lastIntent or ""))
    local branch = string.upper(tostring(ctx.branch or ctx.lastBranch or ""))
    local isEmphasis = (ctx.vocativeEmphasis == true)
        or (inten == "strong" and EMPHASIS_FEELINGS[feeling] == true)
        or EMPHASIS_INTENTS[intent] == true
        or branch == "GREET_ACKNOWLEDGED"
        or (type(ctx.gist) == "table" and ctx.gist.unresolvedOffense ~= nil and (tonumber(ctx.padV) or 0) <= -25)

    local threshold = isEmphasis and 70 or 35
    if nameKnown and type(listenerName) == "string" and listenerName ~= "" and roll < threshold then
        return listenerName, true
    end

    if type(existingVocative) == "string" and existingVocative ~= ""
        and not isPlaceholderName(existingVocative)
        and fam ~= "aversive" and ctx.isEstranged ~= true
    then
        -- Preserve genuine kinship/lover vocatives ("Mom", "Dad", "honey") when non-aversive.
        local lowEx = normLower(existingVocative)
        if lowEx ~= "friend" and lowEx ~= "pal" and lowEx ~= "stranger" then
            return existingVocative, false
        end
    end

    local kinFallback = KinRoles.FallbackVocative(ctx, listenerName, nameKnown)
    if kinFallback then
        return kinFallback, (nameKnown and kinFallback == listenerName)
    end

    return pickRegisterVocative(ctx, roll), false
end

local function fillActorDescriptor(scratch, actorTbl, fallbackName, fallbackGender, fallbackFemale)
    if type(actorTbl) == "table" then return actorTbl end
    scratch.name = fallbackName
    scratch.gender = fallbackGender
    scratch.female = fallbackFemale
    return scratch
end

-- Universal once-per-turn token hydrator shared across Core, PH, DT, and sandbox_worker.
-- Hydrates speaker/listener/target pronouns, dynamic ~35% {listener.vocative},
-- {gist.offense_ref}, {gist.good_deed_ref}, {npc.role_label}, and {speaker.name}.
function Ref.HydrateTurnTokens(ctx, tokens)
    ctx = type(ctx) == "table" and ctx or {}
    tokens = type(tokens) == "table" and tokens or (type(ctx.tokens) == "table" and ctx.tokens or {})

    local speakerSrc = ctx.speakerActor or ctx.npcRecord or ctx.actor
    local listenerSrc = ctx.listenerActor or ctx.player
    local targetSrc = ctx.targetActor or ctx.activeInquiryPeer or (type(ctx.target) == "table" and ctx.target or nil)

    local speakerObj = fillActorDescriptor(
        _speakerScratch, speakerSrc,
        ctx.npcName or ctx.npcFullName or tokens["speaker.name"],
        ctx.gender or ctx.speakerGender, ctx.isFemale or ctx.female
    )
    local listenerObj = fillActorDescriptor(
        _listenerScratch, listenerSrc,
        ctx.playerName or ctx.playerFirstName or tokens["listener.name"],
        ctx.playerGender, ctx.playerIsFemale
    )
    local targetObj = fillActorDescriptor(
        _targetScratch, targetSrc,
        tokens["target.name"] or ctx.targetName,
        ctx.targetGender, ctx.targetIsFemale
    )

    Pronouns.Attach(tokens, "speaker", speakerObj)
    Pronouns.Attach(tokens, "listener", listenerObj)
    Pronouns.Attach(tokens, "target", targetObj)

    local speakerFirst = Ref.FirstTokenName(
        (type(speakerSrc) == "table" and (speakerSrc.firstName or speakerSrc.name or speakerSrc.displayName))
        or ctx.npcName or ctx.npcFullName or tokens["speaker.name"]
    )
    if speakerFirst and (tokens["speaker.name"] == nil or tokens["speaker.name"] == "") then
        tokens["speaker.name"] = speakerFirst
    end

    KinRoles.Hydrate(ctx, tokens, speakerObj)

    local rawListener = (type(listenerSrc) == "table" and (listenerSrc.firstName or listenerSrc.displayName or listenerSrc.name))
        or ctx.playerFirstName or ctx.playerName or ctx.playerAddressName or tokens["listener.name"]
    local listenerFirst = Ref.FirstTokenName(rawListener)

    local rel = type(ctx.relationship) == "table" and ctx.relationship or nil
    local fam = tonumber(ctx.familiarity) or (rel and tonumber(rel.familiarity)) or 0
    local explicitUnknown = (ctx.knowsListenerName == false)
        or (ctx.listenerNameKnown == false)
        or (ctx.knowsName == false)
        or (rel and rel.knowsName == false)
    local bClass = normLower(ctx.bondClass or (rel and type(rel.bond) == "table" and rel.bond.class) or "")
    local bondedKnown = (bClass == "family" or bClass == "lover" or bClass == "friend")
    local explicitKnown = (ctx.knowsListenerName == true) or (ctx.listenerNameKnown == true)
        or (ctx.identityKnown == true) or (ctx.identityNameKnown == true) or (ctx.knowsName == true)
        or (rel and rel.knowsName == true)
        or (ctx.isCompanion == true) or (ctx.isColonist == true)
        or bondedKnown
        or (fam >= 5)
        or Ref.KnowsName(speakerSrc, listenerSrc)
    local nameKnown = (listenerFirst ~= nil) and (not explicitUnknown) and explicitKnown

    local vocative, usedName = Ref.ComputeListenerVocative(ctx, listenerFirst, nameKnown, tokens["listener.vocative"])
    tokens["listener.vocative"] = vocative
    ctx.resolvedVocative = vocative
    ctx.vocativeUsedName = usedName

    if nameKnown and listenerFirst then
        if tokens["listener.name"] == nil or isPlaceholderName(tokens["listener.name"]) then
            tokens["listener.name"] = listenerFirst
        end
    elseif tokens["listener.name"] == nil or isPlaceholderName(tokens["listener.name"]) then
        tokens["listener.name"] = vocative
    end

    if targetSrc and (tokens["target.name"] == nil or tokens["target.name"] == "") then
        local tName = Ref.FirstTokenName(targetSrc.name or targetSrc.displayName or targetSrc.fullName)
        if tName then tokens["target.name"] = tName end
    end

    local rawRole = normLower(tostring(ctx.role or ctx.actorRole or ctx.traderRole or "survivor"))
    if tokens["npc.role_label"] == nil or tokens["npc.role_label"] == "" then
        tokens["npc.role_label"] = ROLE_LABELS[rawRole] or (rawRole ~= "" and rawRole or "survivor")
    end

    local gist = type(ctx.gist) == "table" and ctx.gist or nil
    if not gist then
        local sm = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.ConvoSessionMemory or nil
        local aid = ctx.actorID or ctx.npcID
        if sm and type(sm.GetGist) == "function" and aid then
            gist = sm.GetGist(aid, ctx.targetKey or ctx.playerKey or "player:local")
            if gist then ctx.gist = gist end
        end
    end
    if gist then
        if type(gist.offenseRef) == "string" and gist.offenseRef ~= "" then
            tokens["gist.offense_ref"] = gist.offenseRef
        elseif gist.unresolvedOffense then
            tokens["gist.offense_ref"] = "what you said earlier"
        end
        if type(gist.lastGoodTurnRef) == "string" and gist.lastGoodTurnRef ~= "" then
            tokens["gist.good_deed_ref"] = gist.lastGoodTurnRef
        elseif gist.lastGoodTurnTag then
            tokens["gist.good_deed_ref"] = "helping me out earlier"
        end
    end

    ctx.tokens = tokens
    return tokens, vocative, usedName
end

Ref.ResolveSpeakerKinRole = KinRoles.ResolveSpeakerKinRole
Ref.ResolveBondProfile = KinRoles.ResolveBondProfile
Ref.ResolvePlayerVocativeForSpeaker = KinRoles.ResolvePlayerVocativeForSpeaker

return Ref
