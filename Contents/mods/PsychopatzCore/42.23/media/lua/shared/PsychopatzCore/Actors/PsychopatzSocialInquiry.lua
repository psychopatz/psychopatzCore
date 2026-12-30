-- Reusable Word-of-Mouth / Third-Party Social Inquiry Primitive for PsychopatzCore.
-- Shared by DynamicTrading (DT_STANDALONE + DT_EXPANDED) and ProjectHoomans.
-- Composes grounded 1993 Knox Country answers about peers (roster, role, stat-driven
-- 2-axis personality impressions, bond-colored opinions, whereabouts) plus hearsay
-- referral facts and warm-introduction vouching.
-- Kahlua2-safe Lua 5.1: zero bare table.sort, zero next(), zero circular top-level requires.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.SocialInquiry = PsychopatzCore.SocialInquiry or {}

local Inquiry = PsychopatzCore.SocialInquiry
if type(rawget(PsychopatzCore, "Actors")) == "table" then
    PsychopatzCore.Actors.SocialInquiry = Inquiry
end

Inquiry.SCHEMA_VERSION = 1
Inquiry.DEFAULT_MAX_PEERS = 4
Inquiry.VOUCH_MIN_APPROVAL = 15
Inquiry.VOUCH_FAMILIARITY_BONUS = 6
Inquiry.ASPECTS = { "roster", "role", "personality", "opinion", "whereabouts" }

Inquiry._customAspects = Inquiry._customAspects or {}
Inquiry._contextProviders = Inquiry._contextProviders or {}
Inquiry._providerOrder = Inquiry._providerOrder or {}

local AXIS_ORDER = {
    "compassion",
    "sociability",
    "forgiveness",
    "bravery",
    "materialism",
    "aggression",
    "loyalty",
}

local AXIS_INDEX = {}
for i = 1, #AXIS_ORDER do AXIS_INDEX[AXIS_ORDER[i]] = i end

-- Natural 1993 Knox Country descriptors per personality axis & band.
-- `lead` is used as the opening clause; `follow` is used after a conjunction ("but"/"and").
local AXIS_PHRASES = {
    compassion = {
        high = {
            lead = "looks out for folks when they're down",
            follow = "{subj}'s genuinely kind once you get to know {obj}",
            hint = "helping folks out goes a long way with {obj}",
        },
        low = {
            lead = "keeps things strictly practical and unsentimental",
            follow = "{subj} doesn't waste sympathy on strangers",
            hint = "keep it businesslike - sob stories don't move {obj}",
        },
    },
    sociability = {
        high = {
            lead = "is easy to talk to",
            follow = "{subj} warms up quick if you give {obj} the time of day",
            hint = "taking a minute to chat builds trust fast with {obj}",
        },
        low = {
            lead = "is a little skeptical at first",
            follow = "{subj} keeps {poss} guard up around new faces",
            hint = "give {obj} space and don't push too hard right off the bat",
        },
    },
    forgiveness = {
        high = {
            lead = "doesn't hold a grudge for long",
            follow = "{subj}'s willing to let bygones be bygones if you own up",
            hint = "if you ever mess up, owning it straight earns {obj} back",
        },
        low = {
            lead = "has a long memory for anyone who crosses {obj}",
            follow = "{subj} doesn't forget a slight once it's done",
            hint = "don't double-cross {obj} - you won't get a second chance",
        },
    },
    bravery = {
        high = {
            lead = "doesn't rattle easy when things go sideways",
            follow = "{subj}'s got steady nerves in a tight spot",
            hint = "standing your ground earns {poss} respect quick",
        },
        low = {
            lead = "prefers keeping clear of unnecessary fights",
            follow = "{subj}'s careful and doesn't like taking blind risks",
            hint = "keeping things calm and low-risk puts {obj} at ease",
        },
    },
    materialism = {
        high = {
            lead = "knows the value of every round and can of food",
            follow = "{subj} drives a hard bargain when supplies are on the table",
            hint = "fair trades and good gear are the quickest way to win {obj} over",
        },
        low = {
            lead = "isn't greedy about supplies",
            follow = "{subj} cares more about good company than squeezing every dollar",
            hint = "treating {obj} right matters more than flashing cash",
        },
    },
    aggression = {
        high = {
            lead = "has a short fuse if someone pushes {obj}",
            follow = "{subj} comes in hot when {subj} feels cornered",
            hint = "keep your tone steady and don't crowd {obj}",
        },
        low = {
            lead = "keeps a cool head even when tempers flare",
            follow = "{subj}'d rather talk a problem down than swing first",
            hint = "a level head and calm words always land well with {obj}",
        },
    },
    loyalty = {
        high = {
            lead = "sticks by {poss} people through thick and thin",
            follow = "once {subj}'s in your corner, {subj} doesn't fold",
            hint = "keep your word and {subj}'ll have your back for good",
        },
        low = {
            lead = "looks out for {refl} first",
            follow = "{subj} doesn't tie {refl} down to anyone for long",
            hint = "keep the arrangement mutually useful - don't expect blind favors",
        },
    },
}

-- Positive/warm polarity per (axis, band) so we pick "but" for contrasting traits
-- and "and" for reinforcing traits.
local AXIS_VALENCE = {
    compassion = { high = 1, low = -1 },
    sociability = { high = 1, low = -1 },
    forgiveness = { high = 1, low = -1 },
    bravery = { high = 1, low = -1 },
    materialism = { high = -1, low = 1 },
    aggression = { high = -1, low = 1 },
    loyalty = { high = 1, low = -1 },
}

local QUIRK_HINTS = {
    smoker = "If you want to break the ice, {subj} never turns down cigarettes or a lighter.",
    teetotaler = "Fair warning: don't push booze on {obj} - {subj} can't stand the stuff.",
    bookworm = "{subj} lights up whenever someone turns up old books or magazines.",
    sweet_tooth = "A candy bar or soda will put {obj} in a good mood real quick.",
    coffee_lover = "Spare coffee goes a long way with {obj} on a cold morning.",
    medic = "{subj} always respects folks who keep medical supplies handy.",
    mechanic = "Talk tools or engines and {subj}'ll open right up.",
}

local ROLE_DESCRIPTIONS = {
    merchant = "runs the trades and handles the ledger",
    trader = "runs the trades and handles the ledger",
    guard = "watches the perimeter and keeps us out of trouble",
    medic = "patches folks up and manages the medical kit",
    doctor = "patches folks up and manages the medical kit",
    scavenger = "runs supply sweeps out in the neighborhoods",
    builder = "keeps the defenses and woodwork holding together",
    quartermaster = "keeps track of stores and rations",
    provisioner = "keeps food and water lined up for the group",
    tech = "tinkers with radios, generators, and wiring",
    leader = "keeps everyone organized and calls the shots",
    companion = "travels alongside us and helps watch the road",
    settler = "pitches in around camp wherever hands are needed",
    drifter = "moves light and knows the back roads",
}

local function getDisclosure()
    local d = PsychopatzCore and PsychopatzCore.DisclosureTraits or nil
    if type(d) == "table" then return d end
    local ok, mod = pcall(require, "PsychopatzCore/Actors/PsychopatzDisclosureTraits")
    return (ok and type(mod) == "table") and mod or nil
end

local function getSocialBonds()
    local b = PsychopatzCore and PsychopatzCore.SocialBonds or nil
    if type(b) == "table" then return b end
    local ok, mod = pcall(require, "PsychopatzCore/Actors/PsychopatzSocialBonds")
    return (ok and type(mod) == "table") and mod or nil
end

local function getDialogue()
    local ce = PsychopatzCore and PsychopatzCore.ConvoEngine or nil
    return (ce and type(ce.Dialogue) == "table") and ce.Dialogue or nil
end

local function getDefaultRegistry()
    local actors = PsychopatzCore and PsychopatzCore.Actors or nil
    return (type(actors) == "table" and actors.DefaultRegistry) or nil
end

local function trim(s)
    if type(s) ~= "string" then return "" end
    local out = string.gsub(s, "^%s+", "")
    out = string.gsub(out, "%s+$", "")
    return out
end

local function lowerTrim(s)
    return string.lower(trim(tostring(s or "")))
end

local function stableHash(text)
    local h = 5381
    local s = tostring(text or "")
    for i = 1, #s do
        h = ((h * 33) + string.byte(s, i)) % 2147483647
    end
    return h
end

local function isPlaceholderName(name)
    local low = lowerTrim(name)
    return low == "" or low == "stranger" or low == "unknown"
        or low == "survivor" or low == "npc" or low == "someone"
end

local function extractActorID(actor)
    if type(actor) == "string" then return trim(actor) end
    if type(actor) ~= "table" then return "" end
    local id = actor.actorId or actor.actorID or actor.id or actor.npcID
    return id ~= nil and trim(tostring(id)) or ""
end

local function extractNames(actor)
    if type(actor) ~= "table" then return nil, nil, nil end
    local identity = type(actor.identity) == "table" and actor.identity or {}
    local full = identity.displayName or actor.fullName or actor.displayName or actor.name
    local first = identity.forename or actor.firstName or actor.forename
    local nick = identity.nickname or actor.nickname
    if (not first or isPlaceholderName(first)) and type(full) == "string" then
        local token = string.match(full, "^%s*(%S+)")
        if token and not isPlaceholderName(token) then
            first = token
        end
    end
    if first and isPlaceholderName(first) then first = nil end
    if full and isPlaceholderName(full) then full = nil end
    if nick and isPlaceholderName(nick) then nick = nil end
    return first, full or first, nick
end

local function extractRole(actor)
    if type(actor) ~= "table" then return nil, nil end
    local exts = type(actor.extensions) == "table" and actor.extensions or nil
    local swExt = exts and type(exts["PsychopatzCore.SurvivorWorld"]) == "table" and exts["PsychopatzCore.SurvivorWorld"] or nil
    local phExt = exts and type(exts["ProjectHoomans.ActorExtension"]) == "table" and exts["ProjectHoomans.ActorExtension"] or nil
    local dtExt = exts and type(exts["DT.trader"]) == "table" and exts["DT.trader"] or nil
    local raw = actor.roleID or actor.role or actor.occupation
        or (type(actor.identity) == "table" and (actor.identity.occupation or actor.identity.role))
        or (swExt and swExt.role)
        or (phExt and phExt.role)
        or (dtExt and dtExt.role)
        or actor.providerRole
    local roleID, roleLabel = nil, nil
    if type(raw) == "table" then
        roleID = raw.roleID or raw.id
        roleLabel = raw.roleLabel or raw.label
    elseif type(raw) == "string" and raw ~= "" then
        roleID = raw
    end
    if type(actor.roleLabel) == "string" and actor.roleLabel ~= "" then
        roleLabel = actor.roleLabel
    end
    if roleID then
        roleID = string.lower(trim(tostring(roleID)))
        -- Strip dotted sub-role suffix like "guard.sidearm" -> "guard" for display.
        local base = string.match(roleID, "^([^%.]+)") or roleID
        if not roleLabel or roleLabel == "" then
            roleLabel = string.upper(string.sub(base, 1, 1)) .. string.sub(base, 2)
        end
        return roleID, roleLabel
    end
    return nil, roleLabel
end

local function extractIsFemale(actor)
    if type(actor) ~= "table" then return false end
    if actor.isFemale == true or actor.female == true then return true end
    local identity = type(actor.identity) == "table" and actor.identity or {}
    if identity.isFemale == true or identity.female == true then return true end
    local g = lowerTrim(actor.gender or identity.gender or "")
    return g == "female" or g == "f"
end

local function pronounsFor(actor)
    if extractIsFemale(actor) then
        return { subj = "she", obj = "her", poss = "her", refl = "herself" }
    end
    return { subj = "he", obj = "him", poss = "his", refl = "himself" }
end

local function fillPronouns(template, p)
    local s = tostring(template or "")
    s = string.gsub(s, "{subj}", p.subj)
    s = string.gsub(s, "{obj}", p.obj)
    s = string.gsub(s, "{poss}", p.poss)
    s = string.gsub(s, "{refl}", p.refl)
    return s
end

local function capitalizeSentence(s)
    if type(s) ~= "string" or s == "" then return "" end
    return string.upper(string.sub(s, 1, 1)) .. string.sub(s, 2)
end

local function formatKinNoun(kinNoun, fallback)
    if type(kinNoun) ~= "string" or kinNoun == "" then return fallback end
    local low = lowerTrim(kinNoun)
    if string.sub(low, 1, 3) == "my " then
        return kinNoun
    end
    return "my " .. kinNoun
end

local function getActorPersonality()
    local p = PsychopatzCore and PsychopatzCore.ActorPersonality or nil
    if type(p) == "table" and type(p.Resolve) == "function" then return p end
    local ok, mod = pcall(require, "PsychopatzCore/Actors/PsychopatzActorPersonality")
    return (ok and type(mod) == "table") and mod or nil
end

local function extractPersonality(actor)
    if type(actor) ~= "table" then return {} end
    local pers = getActorPersonality()
    if pers and type(pers.Resolve) == "function" then
        local prof = pers.Resolve(actor)
        if type(prof) == "table" and type(prof.axes) == "table" then
            return prof.axes
        end
    end
    local out = {}
    for i = 1, #AXIS_ORDER do out[AXIS_ORDER[i]] = 50 end
    return out
end

local function extractTraits(actor)
    if type(actor) ~= "table" then return {} end
    if type(actor.traits) == "table" then return actor.traits end
    if type(actor.persona) == "table" and type(actor.persona.traits) == "table" then
        return actor.persona.traits
    end
    return {}
end

local function lookupActorInRegistry(actorID, env)
    actorID = trim(tostring(actorID or ""))
    if actorID == "" then return nil end
    if type(env) == "table" and type(env.resolveActor) == "function" then
        local ok, a = pcall(env.resolveActor, actorID)
        if ok and type(a) == "table" then return a end
    end
    if type(env) == "table" and type(env.actorsByID) == "table" and type(env.actorsByID[actorID]) == "table" then
        return env.actorsByID[actorID]
    end
    local reg = (type(env) == "table" and env.registry) or getDefaultRegistry()
    if reg then
        if type(reg.Peek) == "function" then
            local a = reg:Peek(actorID)
            if type(a) == "table" then return a end
        elseif type(reg.Get) == "function" then
            local a = reg:Get(actorID)
            if type(a) == "table" then return a end
        end
    end
    return nil
end

local function extractRelationshipToTarget(speakerActor, targetKey)
    if type(speakerActor) ~= "table" or not targetKey or targetKey == "" then return nil end
    local social = type(speakerActor.social) == "table" and speakerActor.social or nil
    local rels = type(social) == "table" and social.relationships or speakerActor.relationships
    if type(rels) ~= "table" then return nil end
    local candidates = {
        targetKey,
        "npc:" .. targetKey,
        "actor:" .. targetKey,
        string.gsub(targetKey, "^npc:", ""),
        string.gsub(targetKey, "^actor:", ""),
    }
    for i = 1, #candidates do
        local r = rels[candidates[i]]
        if type(r) == "table" then return r end
    end
    return nil
end

local function extractPlayerRelationship(speakerActor, request)
    local req = type(request) == "table" and request or {}
    if type(req.relationship) == "table" then return req.relationship end
    local playerKey = req.playerKey or "player:local"
    local rel = extractRelationshipToTarget(speakerActor, playerKey)
    if type(rel) == "table" then
        return {
            familiarity = tonumber(req.familiarity) or tonumber(rel.familiarity) or tonumber(rel.trust) or 0,
            approval = tonumber(req.approval) or tonumber(rel.approval) or 0,
            respect = tonumber(req.respect) or tonumber(rel.respect) or 0,
            hostile = req.hostile == true or rel.state == "enemy" or rel.state == "hostile",
            stance = req.stance or rel.state,
        }
    end
    return {
        familiarity = tonumber(req.familiarity) or 0,
        approval = tonumber(req.approval) or 0,
        respect = tonumber(req.respect) or 0,
        hostile = req.hostile == true or lowerTrim(req.stance) == "hostile",
        stance = req.stance or "neutral",
    }
end

local function describePeerBond(speakerActor, targetActor)
    local targetID = extractActorID(targetActor)
    local rel = extractRelationshipToTarget(speakerActor, targetID)
    local approval = type(rel) == "table" and (tonumber(rel.approval) or 0) or 0
    local respect = type(rel) == "table" and (tonumber(rel.respect) or 0) or 0
    local familiarity = type(rel) == "table" and (tonumber(rel.familiarity) or 0) or 0
    local state = type(rel) == "table" and lowerTrim(rel.state or "") or ""
    local quad = "neutral"
    if approval <= -25 or state == "enemy" or state == "rival" then
        quad = "despise"
    elseif approval >= 25 or state == "friend" then
        quad = "close"
    elseif approval >= 10 then
        quad = "warm"
    elseif approval <= -10 then
        quad = "tense"
    end

    local bondDesc = nil
    local bonds = getSocialBonds()
    if bonds and type(bonds.Describe) == "function" and type(rel) == "table" and type(rel.bond) == "table" then
        local ok, desc = pcall(bonds.Describe, rel.bond, targetActor, rel)
        if ok and type(desc) == "table" then bondDesc = desc end
    end

    return {
        exists = type(rel) == "table",
        approval = approval,
        respect = respect,
        familiarity = familiarity,
        state = state,
        relationQuadrant = quad,
        bondClass = bondDesc and bondDesc.bondClass or "none",
        bondKind = bondDesc and bondDesc.bondKind or nil,
        kinNoun = bondDesc and bondDesc.kinNoun or nil,
        isEstranged = bondDesc and bondDesc.isEstranged == true or false,
    }
end

local function compareAxesBySalience(a, b)
    if a.dev ~= b.dev then return a.dev > b.dev end
    return (AXIS_INDEX[a.axis] or 99) < (AXIS_INDEX[b.axis] or 99)
end

local function comparePeers(a, b)
    if (a.priority or 50) ~= (b.priority or 50) then
        return (a.priority or 50) < (b.priority or 50)
    end
    local na = lowerTrim(a.name or a.actorID)
    local nb = lowerTrim(b.name or b.actorID)
    if na ~= nb then return na < nb end
    return tostring(a.actorID) < tostring(b.actorID)
end

-- ============================================================================
-- Public Extension Registries
-- ============================================================================

function Inquiry.RegisterAspect(aspectID, spec)
    aspectID = lowerTrim(aspectID)
    if aspectID == "" or type(spec) ~= "table" or type(spec.evaluate) ~= "function" then
        return false, "invalid_aspect_spec"
    end
    Inquiry._customAspects[aspectID] = spec
    local disc = getDisclosure()
    if disc and type(disc.BASE_PEER_GATES) == "table" and tonumber(spec.baseGate) ~= nil then
        disc.BASE_PEER_GATES[aspectID] = tonumber(spec.baseGate)
    end
    return true
end

function Inquiry.RegisterContextProvider(providerID, fn)
    providerID = trim(tostring(providerID or ""))
    if providerID == "" or type(fn) ~= "function" then return false end
    local existed = Inquiry._contextProviders[providerID] ~= nil
    Inquiry._contextProviders[providerID] = fn
    if not existed then
        Inquiry._providerOrder[#Inquiry._providerOrder + 1] = providerID
        PC_Util.sort(Inquiry._providerOrder)
    end
    return true
end

function Inquiry.UnregisterContextProvider(providerID)
    providerID = trim(tostring(providerID or ""))
    Inquiry._contextProviders[providerID] = nil
    for i = #Inquiry._providerOrder, 1, -1 do
        if Inquiry._providerOrder[i] == providerID then
            table.remove(Inquiry._providerOrder, i)
        end
    end
end

-- ============================================================================
-- Peer Resolution & Name Matching
-- ============================================================================

local function collectProviderContext(speakerActor, options, env)
    local merged = {
        peers = {},
        quirksByActorID = {},
        locationByActorID = {},
        roleHintByActorID = {},
    }
    for i = 1, #Inquiry._providerOrder do
        local pid = Inquiry._providerOrder[i]
        local fn = Inquiry._contextProviders[pid]
        if type(fn) == "function" then
            local ok, res = pcall(fn, speakerActor, options, env)
            if ok and type(res) == "table" then
                if type(res.peers) == "table" then
                    for p = 1, #res.peers do
                        merged.peers[#merged.peers + 1] = res.peers[p]
                    end
                end
                if type(res.quirksByActorID) == "table" then
                    for aid, q in pairs(res.quirksByActorID) do
                        if merged.quirksByActorID[aid] == nil then merged.quirksByActorID[aid] = q end
                    end
                end
                if type(res.locationByActorID) == "table" then
                    for aid, loc in pairs(res.locationByActorID) do
                        if merged.locationByActorID[aid] == nil then merged.locationByActorID[aid] = loc end
                    end
                end
                if type(res.roleHintByActorID) == "table" then
                    for aid, rh in pairs(res.roleHintByActorID) do
                        if merged.roleHintByActorID[aid] == nil then merged.roleHintByActorID[aid] = rh end
                    end
                end
            end
        end
    end
    return merged
end

function Inquiry.ResolvePeers(speakerActor, options, env)
    options = type(options) == "table" and options or {}
    local speakerID = extractActorID(speakerActor)
    local maxPeers = tonumber(options.maxPeers) or Inquiry.DEFAULT_MAX_PEERS
    local provCtx = collectProviderContext(speakerActor, options, env)

    local byID = {}
    local list = {}

    local function addCandidate(raw, priority)
        local actor = nil
        local aid = ""
        if type(raw) == "string" then
            aid = trim(raw)
            actor = lookupActorInRegistry(aid, env)
        elseif type(raw) == "table" then
            aid = extractActorID(raw)
            local regActor = (aid ~= "" and lookupActorInRegistry(aid, env)) or nil
            actor = regActor or raw
            if regActor and raw ~= regActor then
                -- Overlay explicit adapter fields (e.g., caravan roleLabel/quirk) without mutating registry.
                local overlay = {}
                for k, v in pairs(regActor) do overlay[k] = v end
                for k, v in pairs(raw) do
                    if v ~= nil and overlay[k] == nil then overlay[k] = v end
                end
                if raw.roleID and not overlay.roleID then overlay.roleID = raw.roleID end
                if raw.roleLabel and not overlay.roleLabel then overlay.roleLabel = raw.roleLabel end
                if raw.quirk then overlay.quirk = raw.quirk end
                if raw.locationLabel then overlay.locationLabel = raw.locationLabel end
                actor = overlay
            end
        end
        if aid == "" or aid == speakerID then return end
        if string.match(aid, "^player:") or string.match(aid, "^steam:") then return end
        if byID[aid] then
            if priority < byID[aid].priority then byID[aid].priority = priority end
            return
        end
        if type(actor) ~= "table" then return end
        local first, full, nick = extractNames(actor)
        if not first then return end
        local roleID, roleLabel = extractRole(actor)
        local entry = {
            actorID = aid,
            name = first,
            fullName = full or first,
            nickname = nick,
            roleID = roleID,
            roleLabel = roleLabel,
            factionID = actor.factionID or (type(actor.identity) == "table" and actor.identity.factionID) or nil,
            factionName = actor.factionName or (type(actor.identity) == "table" and actor.identity.factionName) or nil,
            quirk = actor.quirk or provCtx.quirksByActorID[aid],
            locationLabel = actor.locationLabel or provCtx.locationByActorID[aid],
            roleHint = actor.roleHint or provCtx.roleHintByActorID[aid],
            priority = priority or 50,
            actor = actor,
        }
        byID[aid] = entry
        list[#list + 1] = entry
    end

    -- 1. Explicit roster passed by caller (highest priority).
    if type(options.roster) == "table" then
        for i = 1, #options.roster do
            addCandidate(options.roster[i], 10)
        end
    end

    -- 2. Context provider peers (caravan/squad/community).
    for i = 1, #provCtx.peers do
        addCandidate(provCtx.peers[i], 15)
    end

    -- 3. Directed social relationships on speakerActor (family/lover/close allies first).
    local social = type(speakerActor) == "table" and speakerActor.social or nil
    local rels = type(social) == "table" and social.relationships or (type(speakerActor) == "table" and speakerActor.relationships) or nil
    if type(rels) == "table" then
        for rawKey, rel in pairs(rels) do
            if type(rawKey) == "string" and type(rel) == "table" and rel.historical ~= true then
                if not string.match(rawKey, "^player:") and not string.match(rawKey, "^steam:") then
                    local cleanID = string.gsub(rawKey, "^npc:", "")
                    cleanID = string.gsub(cleanID, "^actor:", "")
                    local prio = (type(rel.bond) == "table" and rel.bond.class and rel.bond.class ~= "none") and 20 or 30
                    addCandidate(cleanID, prio)
                end
            end
        end
    end

local function extractGroupFields(actor)
    if type(actor) ~= "table" then return nil, nil end
    local exts = type(actor.extensions) == "table" and actor.extensions or nil
    local swExt = exts and type(exts["PsychopatzCore.SurvivorWorld"]) == "table" and exts["PsychopatzCore.SurvivorWorld"] or nil
    local phExt = exts and type(exts["ProjectHoomans.ActorExtension"]) == "table" and exts["ProjectHoomans.ActorExtension"] or nil
    local comm = actor.communityID or actor.groupID
        or (swExt and swExt.communityID)
        or (phExt and phExt.communityID)
    local fac = actor.factionID
        or (type(actor.identity) == "table" and actor.identity.factionID)
        or (swExt and swExt.factionID)
        or (phExt and phExt.factionID)
    return comm, fac
end

    -- 4. Same communityID / groupID / factionID peers from registry / actorsByID.
    local speakerComm, speakerFaction = extractGroupFields(speakerActor)
    if (speakerComm and speakerComm ~= "") or (speakerFaction and speakerFaction ~= "") then
        local map = nil
        if type(env) == "table" and type(env.actorsByID) == "table" then
            map = env.actorsByID
        else
            local reg = (type(env) == "table" and env.registry) or getDefaultRegistry()
            if reg and type(reg.GetRecordsMap) == "function" then
                map = reg:GetRecordsMap()
            end
        end
        if type(map) == "table" then
            for _, other in pairs(map) do
                if type(other) == "table" then
                    local oid = extractActorID(other)
                    if oid ~= "" and oid ~= speakerID then
                        local oComm, oFac = extractGroupFields(other)
                        if speakerComm and speakerComm ~= "" and oComm == speakerComm then
                            addCandidate(other, 25)
                        elseif speakerFaction and speakerFaction ~= "" and oFac == speakerFaction then
                            addCandidate(other, 40)
                        end
                    end
                end
            end
        end
    end

    PC_Util.sort(list, comparePeers)
    if #list > maxPeers then
        local trimmed = {}
        for i = 1, maxPeers do trimmed[i] = list[i] end
        return trimmed, provCtx
    end
    return list, provCtx
end

function Inquiry.MatchPeerByName(peers, queryText)
    if type(peers) ~= "table" or #peers == 0 then return nil end
    local q = lowerTrim(queryText)
    if q == "" then return nil end
    for i = 1, #peers do
        local p = peers[i]
        local first = lowerTrim(p.name)
        local full = lowerTrim(p.fullName)
        local nick = lowerTrim(p.nickname)
        if full ~= "" and (q == full or string.find(q, full, 1, true) ~= nil) then
            return p
        end
        if first ~= "" and (q == first or string.find(" " .. q .. " ", " " .. first .. " ", 1, true) ~= nil
            or string.find(q, "%f[%a]" .. first .. "%f[%A]") ~= nil)
        then
            return p
        end
        if nick ~= "" and (q == nick or string.find(q, "%f[%a]" .. nick .. "%f[%A]") ~= nil) then
            return p
        end
    end
    return nil
end

-- ============================================================================
-- Stat-Driven 2-Axis Personality Impression Composer
-- ============================================================================

function Inquiry.ComposePersonalityImpression(targetActor, speakerBond, speakerContext, salt)
    local first = extractNames(targetActor) or "They"
    local p = pronounsFor(targetActor)
    local stats = extractPersonality(targetActor)
    local quirk = (type(targetActor) == "table" and targetActor.quirk)
        or (type(speakerContext) == "table" and speakerContext.quirk) or nil

    local ranked = {}
    for i = 1, #AXIS_ORDER do
        local axis = AXIS_ORDER[i]
        local val = stats[axis] or 50
        local band = "balanced"
        if val >= 65 then band = "high"
        elseif val <= 35 then band = "low" end
        ranked[#ranked + 1] = {
            axis = axis,
            value = val,
            dev = math.abs(val - 50),
            band = band,
        }
    end
    PC_Util.sort(ranked, compareAxesBySalience)

    local top1 = ranked[1]
    local top2 = ranked[2]
    local activeAxes = {}
    local mainLine = ""

    if top1 and top1.band ~= "balanced" and top2 and top2.band ~= "balanced" then
        activeAxes[1] = top1
        activeAxes[2] = top2
        local p1 = AXIS_PHRASES[top1.axis][top1.band]
        local p2 = AXIS_PHRASES[top2.axis][top2.band]
        local v1 = AXIS_VALENCE[top1.axis][top1.band]
        local v2 = AXIS_VALENCE[top2.axis][top2.band]
        local leadSpec, followSpec = p1, p2
        -- Put the guarded/prickly edge first when contrasting with a warm trait so it
        -- reads naturally: "Bob's a little skeptical at first, but once you get to know him he's genuinely kind."
        if v1 > 0 and v2 < 0 then
            leadSpec, followSpec = p2, p1
        end
        local conj = (v1 ~= v2) and ", but " or ", and "
        local leadText = fillPronouns(leadSpec.lead, p)
        local followText = fillPronouns(followSpec.follow, p)
        mainLine = first .. " " .. leadText .. conj .. followText .. "."
    elseif top1 and top1.band ~= "balanced" then
        activeAxes[1] = top1
        local p1 = AXIS_PHRASES[top1.axis][top1.band]
        mainLine = first .. " " .. fillPronouns(p1.lead, p) .. "."
    else
        local idx = (stableHash(tostring(salt or first)) % 2) + 1
        if idx == 1 then
            mainLine = first .. "'s pretty level-headed - doesn't rattle easy, doesn't start trouble."
        else
            mainLine = first .. "'s steady enough. Keeps " .. p.poss .. " head down and pulls " .. p.poss .. " weight."
        end
    end

    -- Speaker-bond tint on the framing.
    if type(speakerBond) == "table" then
        if speakerBond.relationQuadrant == "despise" or speakerBond.isEstranged == true then
            mainLine = "If you ask me, " .. mainLine
        elseif speakerBond.bondClass == "family" or speakerBond.bondClass == "lover" then
            local kin = formatKinNoun(speakerBond.kinNoun, first)
            mainLine = "Known " .. kin .. " long enough to tell you: " .. mainLine
        end
    end

    -- Actionable "how to win them over" social hint.
    local hint = nil
    local quirkKey = lowerTrim(quirk)
    if quirkKey ~= "" and QUIRK_HINTS[quirkKey] then
        hint = capitalizeSentence(fillPronouns(QUIRK_HINTS[quirkKey], p))
    elseif activeAxes[1] then
        local hintSpec = AXIS_PHRASES[activeAxes[1].axis][activeAxes[1].band]
        if hintSpec and hintSpec.hint then
            hint = capitalizeSentence(fillPronouns(hintSpec.hint, p)) .. "."
        end
    end

    local fullText = hint and (mainLine .. " " .. hint) or mainLine
    return {
        text = fullText,
        axes = activeAxes,
        hint = hint,
        quirk = quirkKey ~= "" and quirkKey or nil,
        pronoun = p,
    }
end

-- ============================================================================
-- Dialogue Pool Helper & Built-in Aspect Evaluators
-- ============================================================================

local function pickPoolOrFallback(poolID, ctx, fallback)
    local dlg = getDialogue()
    if dlg and type(dlg.Pick) == "function" then
        local ok, line = pcall(dlg.Pick, poolID, ctx or {})
        if ok and type(line) == "string" and line ~= "" then
            return line
        end
    end
    return fallback
end

local function formatRoleClause(peer)
    local roleKey = lowerTrim(peer.roleID)
    local baseRole = string.match(roleKey, "^([^%.]+)") or roleKey
    if type(peer.roleHint) == "string" and peer.roleHint ~= "" then
        return peer.roleHint
    end
    if ROLE_DESCRIPTIONS[baseRole] then
        return ROLE_DESCRIPTIONS[baseRole]
    end
    if peer.roleLabel and peer.roleLabel ~= "" then
        return "works as our " .. string.lower(peer.roleLabel)
    end
    return "travels with us and pulls their weight"
end

local function sanitizePeerSummaries(peers)
    local out = {}
    for i = 1, #peers do
        local p = peers[i]
        out[#out + 1] = {
            actorID = p.actorID,
            name = p.name,
            fullName = p.fullName,
            roleID = p.roleID,
            roleLabel = p.roleLabel,
            factionID = p.factionID,
            factionName = p.factionName,
            nameKnown = true,
        }
    end
    return out
end

local function buildPeerReferral(peer, speakerRel, peerBond, extraFacts)
    local facts = {}
    if peer.name and peer.name ~= "" then
        facts["identity.name"] = { value = peer.name, status = "known" }
    end
    if peer.roleID and peer.roleID ~= "" then
        facts["role.identity"] = {
            value = { roleID = peer.roleID, roleLabel = peer.roleLabel or peer.roleID },
            status = "known",
        }
    end
    if peer.factionID and peer.factionID ~= "" and peer.factionName and peer.factionName ~= "" then
        facts["faction.identity"] = {
            value = { factionID = peer.factionID, factionName = peer.factionName },
            status = "known",
        }
    end
    if type(extraFacts) == "table" then
        for k, v in pairs(extraFacts) do
            facts[k] = v
        end
    end
    local approval = tonumber(speakerRel and speakerRel.approval) or 0
    local peerWarm = (not peerBond) or (peerBond.relationQuadrant ~= "despise" and peerBond.isEstranged ~= true)
    local vouch = (approval >= Inquiry.VOUCH_MIN_APPROVAL) and peerWarm
    return {
        subjectActorID = peer.actorID,
        facts = facts,
        vouch = vouch,
    }
end

local function naturalPeerMention(peer, bond)
    local name = tostring(peer and peer.name or "")
    if type(bond) == "table" and (bond.bondClass == "family" or bond.bondClass == "lover")
        and type(bond.kinNoun) == "string" and bond.kinNoun ~= ""
    then
        return "my " .. bond.kinNoun .. " " .. name
    end
    return name
end

local function formatExtraPeersPhrase(extraCount)
    if extraCount == 1 then return " and one other" end
    if extraCount == 2 then return " and a couple others" end
    return " and a few others"
end

local function evaluateRoster(speakerActor, peers, speakerRel, env)
    if #peers == 0 then
        local text = pickPoolOrFallback("core.social_inquiry.solo", {
            stance = speakerRel.stance or "neutral",
        }, "It's just me out here. Nobody else watching my back.")
        return text, {}, {}
    end

    local referrals = {}
    local bonds = {}
    for i = 1, #peers do
        local bond = describePeerBond(speakerActor, peers[i].actor)
        bonds[i] = bond
        referrals[#referrals + 1] = buildPeerReferral(peers[i], speakerRel, bond)
    end

    local text
    if #peers == 1 then
        local p1 = peers[1]
        local b1 = bonds[1]
        local mention1 = naturalPeerMention(p1, b1)
        if b1 and (b1.bondClass == "family" or b1.bondClass == "lover") then
            text = "Just me and " .. mention1 .. " out here - " .. p1.name .. " " .. formatRoleClause(p1) .. "."
        elseif b1 and b1.relationQuadrant == "close" then
            text = "It's me and " .. p1.name .. " out here - " .. formatRoleClause(p1) .. ". Solid company."
        else
            text = p1.name .. " is with me - " .. formatRoleClause(p1) .. "."
        end
    elseif #peers == 2 then
        local p1, p2 = peers[1], peers[2]
        local m1 = naturalPeerMention(p1, bonds[1])
        local m2 = naturalPeerMention(p2, bonds[2])
        text = "I'm traveling with " .. m1 .. " and " .. m2 .. ". "
            .. p1.name .. " " .. formatRoleClause(p1) .. "."
    else
        local names = {}
        local shown = math.min(3, #peers)
        for i = 1, shown do
            names[#names + 1] = naturalPeerMention(peers[i], bonds[i])
        end
        local extraCount = #peers - shown
        if extraCount > 0 then
            text = "I'm running with " .. table.concat(names, ", ")
                .. formatExtraPeersPhrase(extraCount) .. "."
        else
            local last = table.remove(names)
            text = "I'm running with " .. table.concat(names, ", ") .. ", and " .. last .. "."
        end
    end

    if (tonumber(speakerRel.approval) or 0) >= Inquiry.VOUCH_MIN_APPROVAL then
        text = text .. " Tell " .. (#peers == 1 and pronounsFor(peers[1].actor).obj or "them")
            .. " I sent you if you cross paths."
    end
    return text, sanitizePeerSummaries(peers), referrals
end

local function evaluateGroupCheckIn(speakerActor, peers, speakerRel)
    if #peers == 0 then
        return "Just you and me right now, and I've got no complaints.", {}, {}
    end

    local referrals = {}
    local closePeer, closeBond = nil, nil
    local tensePeer, tenseBond = nil, nil
    for i = 1, #peers do
        local p = peers[i]
        local bond = describePeerBond(speakerActor, p.actor)
        referrals[#referrals + 1] = buildPeerReferral(p, speakerRel, bond)
        if bond.isEstranged == true or bond.relationQuadrant == "despise" or bond.relationQuadrant == "tense" then
            if not tensePeer or bond.approval < tenseBond.approval then
                tensePeer, tenseBond = p, bond
            end
        elseif bond.relationQuadrant == "close" or bond.relationQuadrant == "warm"
            or bond.bondClass == "family" or bond.bondClass == "lover"
        then
            if not closePeer or bond.approval > closeBond.approval then
                closePeer, closeBond = p, bond
            end
        end
    end

    local text
    if tensePeer and closePeer then
        local cMention = naturalPeerMention(closePeer, closeBond)
        text = "Mostly holding steady - " .. cMention .. " has been good to lean on, though "
            .. tensePeer.name .. " and I have been rubbing each other the wrong way."
    elseif tensePeer then
        if tenseBond.relationQuadrant == "despise" or tenseBond.isEstranged == true then
            text = "Honestly? Me and " .. tensePeer.name .. " aren't seeing eye to eye at all. I'm keeping my distance."
        else
            text = "Getting by, mostly. " .. tensePeer.name .. " and I have had a few rough words lately, nothing we can't work through."
        end
    elseif closePeer then
        local cMention = naturalPeerMention(closePeer, closeBond)
        if #peers == 1 then
            text = "Real well. Having " .. cMention .. " around keeps my head on straight."
        else
            text = "We're pulling together alright. " .. cMention .. " has been watching my back, and the rest are holding their end."
        end
    elseif #peers == 1 then
        text = "Me and " .. peers[1].name .. " are getting along fine - quiet, steady, no drama."
    else
        text = "Everyone's pulling their weight - " .. peers[1].name .. ", " .. peers[2].name
            .. (#peers > 2 and ", the whole lot" or "") .. ". No complaints from me."
    end
    return text, sanitizePeerSummaries(peers), referrals
end

local function evaluateRole(speakerActor, peer, speakerRel)
    local p = pronounsFor(peer.actor)
    local bond = describePeerBond(speakerActor, peer.actor)
    local text = peer.name .. " " .. formatRoleClause(peer) .. "."
    if peer.roleLabel and peer.roleLabel ~= "" then
        text = peer.name .. "'s our " .. string.lower(peer.roleLabel) .. " - " .. p.subj .. " " .. formatRoleClause(peer) .. "."
    end
    return text, sanitizePeerSummaries({ peer }), { buildPeerReferral(peer, speakerRel, bond) }
end

local function evaluatePersonality(speakerActor, peer, speakerRel, speakerID)
    local bond = describePeerBond(speakerActor, peer.actor)
    local comp = Inquiry.ComposePersonalityImpression(peer.actor, bond, {
        quirk = peer.quirk,
    }, tostring(speakerID or "") .. ":" .. tostring(peer.actorID))
    local extraFacts = {}
    for i = 1, #comp.axes do
        local a = comp.axes[i]
        extraFacts["personality." .. a.axis] = { value = a.band, status = "suspected" }
    end
    if comp.quirk then
        extraFacts["social.quirk"] = { value = comp.quirk, status = "suspected" }
    end
    return comp.text, sanitizePeerSummaries({ peer }), { buildPeerReferral(peer, speakerRel, bond, extraFacts) }
end

local function evaluateOpinion(speakerActor, peer, speakerRel, speakerID)
    local bond = describePeerBond(speakerActor, peer.actor)
    local p = pronounsFor(peer.actor)
    local text
    local sentiment = "neutral"
    if bond.isEstranged then
        sentiment = "estranged"
        local kin = formatKinNoun(bond.kinNoun, peer.name)
        text = "We share history - " .. peer.name .. "'s " .. kin
            .. " - but we haven't seen eye to eye in a long time."
    elseif bond.bondClass == "family" then
        sentiment = "family"
        local kin = formatKinNoun(bond.kinNoun, "family")
        text = peer.name .. "'s " .. kin .. ". I'd put myself between " .. p.obj .. " and a horde without thinking twice."
    elseif bond.bondClass == "lover" then
        sentiment = "lover"
        text = peer.name .. " means everything to me. Keeping " .. p.obj .. " safe is half the reason I'm still breathing."
    elseif bond.relationQuadrant == "despise" then
        sentiment = "hostile"
        text = "Honestly? " .. peer.name .. " rubs me the wrong way. We keep out of each other's hair and leave it at that."
    elseif bond.relationQuadrant == "tense" then
        sentiment = "tense"
        text = "Me and " .. peer.name .. " butt heads now and then, but we make it work when it counts."
    elseif bond.relationQuadrant == "close" then
        sentiment = "close"
        text = peer.name .. "'s one of the few people left I actually trust with my back turned."
    elseif bond.relationQuadrant == "warm" then
        sentiment = "warm"
        text = "Good folks. Never had a reason to doubt " .. peer.name .. "."
    else
        sentiment = "neutral"
        text = "We get along fine. " .. peer.name .. " does " .. p.poss .. " job and I do mine."
    end
    local extraFacts = {
        ["social.opinion." .. tostring(speakerID or "peer")] = {
            value = sentiment,
            status = "suspected",
        },
    }
    -- Visible infection/dirty-bandage suspicion whisper (0 bytes persisted).
    local atm = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.ConvoAtmosphere or nil
    if atm and type(atm.ResolveInfectionTension) == "function" and type(peer.actor) == "table" then
        local inf = atm.ResolveInfectionTension(peer.actor, nil)
        if type(inf) == "table" and inf.kind then
            text = text .. " Keep this between us, though - " .. p.subj .. "'s been looking pale and hiding a bandage lately."
            extraFacts["health.suspected_infection"] = { value = inf.kind, status = "suspected" }
        end
    end
    return text, sanitizePeerSummaries({ peer }), { buildPeerReferral(peer, speakerRel, bond, extraFacts) }
end

local function evaluateWhereabouts(speakerActor, peer, speakerRel)
    local bond = describePeerBond(speakerActor, peer.actor)
    local p = pronounsFor(peer.actor)
    local loc = peer.locationLabel
    if (not loc or loc == "") and type(peer.actor) == "table" then
        local area = peer.actor.locationLabel or peer.actor.settlementName or peer.actor.regionName
        if type(area) == "string" and area ~= "" then
            loc = area
        elseif tonumber(peer.actor.x) and tonumber(peer.actor.y) then
            local callout = PsychopatzCore and PsychopatzCore.LocationCallout or nil
            if callout and type(callout.Describe) == "function" then
                local ok, desc = pcall(callout.Describe, tonumber(peer.actor.x), tonumber(peer.actor.y))
                if ok and type(desc) == "string" and desc ~= "" then loc = desc end
            end
        end
    end
    local text
    if loc and loc ~= "" then
        text = "Last I checked, " .. peer.name .. " was around " .. loc .. "."
    else
        text = peer.name .. " should still be nearby with the rest of our setup - " .. p.subj .. " doesn't wander far."
    end
    local extraFacts = {}
    if loc and loc ~= "" then
        extraFacts["location.last_known"] = { value = loc, status = "suspected" }
    end
    return text, sanitizePeerSummaries({ peer }), { buildPeerReferral(peer, speakerRel, bond, extraFacts) }
end

-- ============================================================================
-- Main Entry Point
-- ============================================================================

function Inquiry.Evaluate(speakerActor, request, env)
    if type(speakerActor) ~= "table" then
        return { ok = false, allowed = false, reason = "speaker_required", responseText = "", peers = {}, referrals = {} }
    end
    request = type(request) == "table" and request or {}
    local aspect = lowerTrim(request.aspect or "roster")
    local speakerID = extractActorID(speakerActor)
    local speakerRel = extractPlayerRelationship(speakerActor, request)
    local speakerTraits = request.traits or extractTraits(speakerActor)
    local peers = Inquiry.ResolvePeers(speakerActor, request, env)

    local targetPeer = nil
    if aspect ~= "roster" then
        if request.targetActorID and tostring(request.targetActorID) ~= "" then
            local tid = trim(tostring(request.targetActorID))
            for i = 1, #peers do
                if peers[i].actorID == tid then targetPeer = peers[i]; break end
            end
        end
        if not targetPeer and type(request.queryText) == "string" and request.queryText ~= "" then
            targetPeer = Inquiry.MatchPeerByName(peers, request.queryText)
        end
        if not targetPeer and #peers == 1 and request.allowSinglePeerFallback ~= false then
            targetPeer = peers[1]
        end
    end

    local peerBond = targetPeer and describePeerBond(speakerActor, targetPeer.actor) or nil
    local disc = getDisclosure()
    local gate = (disc and type(disc.EvaluateGate) == "function")
        and disc.EvaluateGate("peer", aspect, speakerRel, speakerTraits, peerBond)
        or { allowed = true, effectiveScore = 0, threshold = 0, reason = "allowed" }

    if not gate.allowed then
        local text = pickPoolOrFallback("core.social_inquiry.guarded", {
            stance = speakerRel.stance or "neutral",
            socialStyle = speakerActor.socialStyle or "guarded",
        }, "I don't talk about my people with folks I barely know.")
        return {
            ok = true,
            allowed = false,
            reason = gate.reason,
            gate = gate,
            aspect = aspect,
            responseText = text,
            peers = {},
            referrals = {},
        }
    end

    if aspect == "roster" then
        local text, summaries, referrals = evaluateRoster(speakerActor, peers, speakerRel, env)
        return {
            ok = true,
            allowed = true,
            reason = "allowed",
            gate = gate,
            aspect = aspect,
            responseText = text,
            peers = summaries,
            referrals = referrals,
        }
    end

    if aspect == "group_checkin" then
        local text, summaries, referrals = evaluateGroupCheckIn(speakerActor, peers, speakerRel)
        return {
            ok = true,
            allowed = true,
            reason = "allowed",
            gate = gate,
            aspect = aspect,
            responseText = text,
            peers = summaries,
            referrals = referrals,
        }
    end

    if not targetPeer then
        local text = pickPoolOrFallback("core.social_inquiry.unknown_peer", {
            stance = speakerRel.stance or "neutral",
        }, "Can't say I know who you're talking about.")
        return {
            ok = true,
            allowed = true,
            reason = "peer_not_found",
            gate = gate,
            aspect = aspect,
            responseText = text,
            peers = sanitizePeerSummaries(peers),
            referrals = {},
        }
    end

    local custom = Inquiry._customAspects[aspect]
    if custom then
        local okC, text, extraFacts = pcall(custom.evaluate, speakerActor, targetPeer, speakerRel, peerBond, env)
        if okC and type(text) == "string" and text ~= "" then
            return {
                ok = true,
                allowed = true,
                reason = "allowed",
                gate = gate,
                aspect = aspect,
                activePeer = sanitizePeerSummaries({ targetPeer })[1],
                responseText = text,
                peers = sanitizePeerSummaries(peers),
                referrals = { buildPeerReferral(targetPeer, speakerRel, peerBond, extraFacts) },
            }
        end
    end

    local text, summaries, referrals
    if aspect == "role" then
        text, summaries, referrals = evaluateRole(speakerActor, targetPeer, speakerRel)
    elseif aspect == "personality" then
        text, summaries, referrals = evaluatePersonality(speakerActor, targetPeer, speakerRel, speakerID)
    elseif aspect == "opinion" then
        text, summaries, referrals = evaluateOpinion(speakerActor, targetPeer, speakerRel, speakerID)
    elseif aspect == "whereabouts" then
        text, summaries, referrals = evaluateWhereabouts(speakerActor, targetPeer, speakerRel)
    else
        text, summaries, referrals = evaluatePersonality(speakerActor, targetPeer, speakerRel, speakerID)
    end

    return {
        ok = true,
        allowed = true,
        reason = "allowed",
        gate = gate,
        aspect = aspect,
        activePeer = summaries[1],
        responseText = text,
        peers = sanitizePeerSummaries(peers),
        referrals = referrals,
    }
end

-- ============================================================================
-- Compact Word-of-Mouth Intel Formatter (Dossier / Relationship Panel Surface)
-- ============================================================================

local HINT_LABELS = {
    compassion = { high = "Kind", low = "Unsentimental" },
    sociability = { high = "Sociable", low = "Skeptical" },
    forgiveness = { high = "Forgiving", low = "Holds grudges" },
    bravery = { high = "Steady", low = "Cautious" },
    materialism = { high = "Hard bargainer", low = "Generous" },
    aggression = { high = "Short fuse", low = "Level-headed" },
    loyalty = { high = "Loyal", low = "Self-reliant" },
}

local QUIRK_SHORT_LABELS = {
    smoker = "Smokes",
    teetotaler = "Hates booze",
    bookworm = "Likes books",
    sweet_tooth = "Likes sweets",
    coffee_lover = "Likes coffee",
}

-- Formats cached ActorKnowledgeClient hearsay (`personalityHints`, `socialQuirk`)
-- into a single compact UI badge line (0 extra network traffic).
function Inquiry.FormatKnowledgeSummary(snapshot)
    if type(snapshot) ~= "table" then return nil end
    local parts = {}
    local hints = snapshot.personalityHints
    if type(hints) == "table" then
        for i = 1, #AXIS_ORDER do
            local axis = AXIS_ORDER[i]
            local rec = hints[axis]
            local band = type(rec) == "table" and rec.value or rec
            local map = HINT_LABELS[axis]
            if map and band and map[band] then
                parts[#parts + 1] = map[band]
                if #parts >= 2 then break end
            end
        end
    end
    local qKey = lowerTrim(snapshot.socialQuirk or "")
    if qKey ~= "" and QUIRK_SHORT_LABELS[qKey] then
        parts[#parts + 1] = QUIRK_SHORT_LABELS[qKey]
    end
    if #parts == 0 then return nil end
    return "Word of mouth: " .. table.concat(parts, " | ")
end

-- ============================================================================
-- Event-Driven Nearby-Peer Interjections (0 OnTick; called strictly on submit)
-- ============================================================================

local function isActorInNearbySet(actorID, nearbyActorIDs)
    if not actorID or actorID == "" or type(nearbyActorIDs) ~= "table" then return false end
    if nearbyActorIDs[actorID] == true then return true end
    for i = 1, #nearbyActorIDs do
        if tostring(nearbyActorIDs[i] or "") == actorID then return true end
    end
    return false
end

-- Returns an optional 1-line interjection `{ speakerActorID, speakerName, text }`
-- when a discussed peer (or bonded peer during a threat) is physically nearby.
function Inquiry.TryNearbyInterjection(speakerActor, targetPeer, eventKind, nearbyActorIDs, salt)
    if type(nearbyActorIDs) ~= "table" then return nil end
    local kind = lowerTrim(eventKind or "")
    if kind == "threat" or kind == "assault" or kind == "insult" or kind == "ripoff"
        or kind == "saved" or kind == "medical_aid" or kind == "gift" or kind == "gift_major"
    then
        local peers = Inquiry.ResolvePeers(speakerActor, { maxPeers = 3 })
        local sc = PsychopatzCore and PsychopatzCore.SocialConsequences or nil
        if sc and type(sc.BuildWitnessReaction) == "function" and #peers > 0 then
            local wit = sc.BuildWitnessReaction(speakerActor, kind, peers, nearbyActorIDs)
            if wit then return wit end
        end
        if kind == "threat" then
            local speakerFirst = extractNames(speakerActor) or "them"
            for i = 1, #peers do
                local p = peers[i]
                if isActorInNearbySet(p.actorID, nearbyActorIDs) then
                    local idx = (stableHash(tostring(salt or p.actorID) .. ":thr") % 2) + 1
                    local line = (idx == 1)
                        and ("Hey - step back from " .. speakerFirst .. ".")
                        or ("Easy there. Don't push " .. speakerFirst .. ".")
                    return { speakerActorID = p.actorID, speakerName = p.name, text = line }
                end
            end
        end
        return nil
    end

    if type(targetPeer) == "table" and targetPeer.actorID and targetPeer.name
        and isActorInNearbySet(targetPeer.actorID, nearbyActorIDs)
        and (kind == "personality" or kind == "opinion" or kind == "role")
    then
        local idx = (stableHash(tostring(salt or targetPeer.actorID) .. ":" .. kind) % 2) + 1
        local line = (idx == 1)
            and "Hey, I'm standing right here, you know."
            or "You can just ask me yourself."
        return {
            speakerActorID = targetPeer.actorID,
            speakerName = targetPeer.name,
            text = line,
        }
    end
    return nil
end

return Inquiry
