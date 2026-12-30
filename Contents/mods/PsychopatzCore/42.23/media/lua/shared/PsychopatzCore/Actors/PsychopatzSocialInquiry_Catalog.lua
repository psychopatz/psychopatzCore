-- Phrase catalogs, metadata tables, and actor/bond extraction helpers for SocialInquiry.
-- Loaded by PsychopatzSocialInquiry.lua; attaches shared helpers to Inquiry.Internal.
-- Kahlua2-safe Lua 5.1: zero bare table.sort, zero next(), zero %f[...] frontier patterns.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.SocialInquiry = PsychopatzCore.SocialInquiry or {}

local Inquiry = PsychopatzCore.SocialInquiry
local I = Inquiry.Internal or {}
Inquiry.Internal = I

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

I.AXIS_ORDER = AXIS_ORDER
I.AXIS_INDEX = AXIS_INDEX
I.AXIS_PHRASES = AXIS_PHRASES
I.AXIS_VALENCE = AXIS_VALENCE
I.QUIRK_HINTS = QUIRK_HINTS
I.ROLE_DESCRIPTIONS = ROLE_DESCRIPTIONS
I.HINT_LABELS = HINT_LABELS
I.QUIRK_SHORT_LABELS = QUIRK_SHORT_LABELS

function I.getDisclosure()
    local d = PsychopatzCore and PsychopatzCore.DisclosureTraits or nil
    if type(d) == "table" then return d end
    local ok, mod = pcall(require, "PsychopatzCore/Actors/PsychopatzDisclosureTraits")
    return (ok and type(mod) == "table") and mod or nil
end

function I.getSocialBonds()
    local b = PsychopatzCore and PsychopatzCore.SocialBonds or nil
    if type(b) == "table" then return b end
    local ok, mod = pcall(require, "PsychopatzCore/Actors/PsychopatzSocialBonds")
    return (ok and type(mod) == "table") and mod or nil
end

function I.getDialogue()
    local ce = PsychopatzCore and PsychopatzCore.ConvoEngine or nil
    return (ce and type(ce.Dialogue) == "table") and ce.Dialogue or nil
end

function I.getDefaultRegistry()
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

local function isAsciiAlpha(b)
    if not b then return false end
    return (b >= 65 and b <= 90) or (b >= 97 and b <= 122)
end

-- Pure-Lua whole-word lookup (avoids Kahlua2-incompatible %f[...] frontier patterns).
function I.containsWholeWord(haystack, needle)
    if type(haystack) ~= "string" or type(needle) ~= "string" or needle == "" then
        return false
    end
    local pos = 1
    local hLen = #haystack
    while pos <= hLen do
        local s, e = string.find(haystack, needle, pos, true)
        if not s then return false end
        local beforeOK = (s == 1) or not isAsciiAlpha(string.byte(haystack, s - 1))
        local afterOK = (e == hLen) or not isAsciiAlpha(string.byte(haystack, e + 1))
        if beforeOK and afterOK then return true end
        pos = s + 1
    end
    return false
end

function I.trim(s) return trim(s) end
function I.lowerTrim(s) return lowerTrim(s) end

function I.stableHash(text)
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

function I.extractActorID(actor)
    if type(actor) == "string" then return trim(actor) end
    if type(actor) ~= "table" then return "" end
    local id = actor.actorId or actor.actorID or actor.id or actor.npcID
    return id ~= nil and trim(tostring(id)) or ""
end

function I.extractNames(actor)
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

function I.extractRole(actor)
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
        local base = string.match(roleID, "^([^%.]+)") or roleID
        if not roleLabel or roleLabel == "" then
            roleLabel = string.upper(string.sub(base, 1, 1)) .. string.sub(base, 2)
        end
        return roleID, roleLabel
    end
    return nil, roleLabel
end

function I.extractGroupFields(actor)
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

function I.extractIsFemale(actor)
    if type(actor) ~= "table" then return false end
    if actor.isFemale == true or actor.female == true then return true end
    local identity = type(actor.identity) == "table" and actor.identity or {}
    if identity.isFemale == true or identity.female == true then return true end
    local g = lowerTrim(actor.gender or identity.gender or "")
    return g == "female" or g == "f"
end

function I.pronounsFor(actor)
    if I.extractIsFemale(actor) then
        return { subj = "she", obj = "her", poss = "her", refl = "herself" }
    end
    return { subj = "he", obj = "him", poss = "his", refl = "himself" }
end

function I.fillPronouns(template, p)
    local s = tostring(template or "")
    s = string.gsub(s, "{subj}", p.subj)
    s = string.gsub(s, "{obj}", p.obj)
    s = string.gsub(s, "{poss}", p.poss)
    s = string.gsub(s, "{refl}", p.refl)
    return s
end

function I.capitalizeSentence(s)
    if type(s) ~= "string" or s == "" then return "" end
    return string.upper(string.sub(s, 1, 1)) .. string.sub(s, 2)
end

function I.formatKinNoun(kinNoun, fallback)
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

function I.extractPersonality(actor)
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

function I.extractTraits(actor)
    if type(actor) ~= "table" then return {} end
    if type(actor.traits) == "table" then return actor.traits end
    if type(actor.persona) == "table" and type(actor.persona.traits) == "table" then
        return actor.persona.traits
    end
    return {}
end

function I.lookupActorInRegistry(actorID, env)
    actorID = trim(tostring(actorID or ""))
    if actorID == "" then return nil end
    if type(env) == "table" and type(env.resolveActor) == "function" then
        local ok, a = pcall(env.resolveActor, actorID)
        if ok and type(a) == "table" then return a end
    end
    if type(env) == "table" and type(env.actorsByID) == "table" and type(env.actorsByID[actorID]) == "table" then
        return env.actorsByID[actorID]
    end
    local reg = (type(env) == "table" and env.registry) or I.getDefaultRegistry()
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

function I.extractRelationshipToTarget(speakerActor, targetKey)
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

function I.extractPlayerRelationship(speakerActor, request)
    local req = type(request) == "table" and request or {}
    if type(req.relationship) == "table" then return req.relationship end
    local playerKey = req.playerKey or "player:local"
    local rel = I.extractRelationshipToTarget(speakerActor, playerKey)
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

function I.describePeerBond(speakerActor, targetActor)
    local targetID = I.extractActorID(targetActor)
    local rel = I.extractRelationshipToTarget(speakerActor, targetID)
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
    local bonds = I.getSocialBonds()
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

function I.compareAxesBySalience(a, b)
    if a.dev ~= b.dev then return a.dev > b.dev end
    return (AXIS_INDEX[a.axis] or 99) < (AXIS_INDEX[b.axis] or 99)
end

function I.comparePeers(a, b)
    if (a.priority or 50) ~= (b.priority or 50) then
        return (a.priority or 50) < (b.priority or 50)
    end
    local na = lowerTrim(a.name or a.actorID)
    local nb = lowerTrim(b.name or b.actorID)
    if na ~= nb then return na < nb end
    return tostring(a.actorID) < tostring(b.actorID)
end

return I
