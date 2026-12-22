-- Mod-agnostic declarative Voice Register & Role Profile Registry.
-- Maps unlimited specific NPC archetypes/roles into 5 core Voice Registers
-- (rough, mercantile, tactical, warm, guarded) while preserving exact role IDs
-- for signature overrides, role-weighted choice biases, and ambient topic seeds.
-- Reusable by both ProjectHoomans and standalone DynamicTrading.
-- Kahlua2-safe Lua 5.1.
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Registry = PsychopatzCore.ConvoEngine.VoiceProfileRegistry or {}
PsychopatzCore.ConvoEngine.VoiceProfileRegistry = Registry

Registry.VERSION = 1

Registry.VALID_REGISTERS = {
    rough = true,
    mercantile = true,
    tactical = true,
    warm = true,
    guarded = true,
}

Registry._roles = Registry._roles or {}
Registry._aliases = Registry._aliases or {}

local function normKey(value)
    local s = string.lower(tostring(value or ""))
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    return s
end

local function copyShallow(tbl)
    local out = {}
    if type(tbl) ~= "table" then return out end
    for k, v in pairs(tbl) do out[k] = v end
    return out
end

---Registers (or updates) a role profile in 1 declarative entry.
---spec = { voiceRegister = "rough"|"mercantile"|"tactical"|"warm"|"guarded",
---         choiceBias = { STRATEGY = delta, ... },
---         topicSeeds = { { motive=..., intent=..., speechAct=..., subject=..., topic=..., storyID=... }, ... },
---         aliases = { "bandit", "raider", ... } }
function Registry.RegisterRole(roleId, spec)
    local id = normKey(roleId)
    if id == "" or type(spec) ~= "table" then return false, "invalid_role_spec" end
    local reg = normKey(spec.voiceRegister or "guarded")
    if not Registry.VALID_REGISTERS[reg] then reg = "guarded" end

    local bias = {}
    if type(spec.choiceBias) == "table" then
        for strat, delta in pairs(spec.choiceBias) do
            local k = string.upper(tostring(strat or ""))
            local n = tonumber(delta)
            if k ~= "" and n ~= nil then
                bias[k] = n
            end
        end
    end

    local seeds = {}
    if type(spec.topicSeeds) == "table" then
        for i = 1, #spec.topicSeeds do
            local row = spec.topicSeeds[i]
            if type(row) == "table" then
                seeds[#seeds + 1] = copyShallow(row)
            end
        end
    end

    Registry._roles[id] = {
        id = id,
        voiceRegister = reg,
        choiceBias = bias,
        topicSeeds = seeds,
    }
    Registry._aliases[id] = id

    if type(spec.aliases) == "table" then
        for i = 1, #spec.aliases do
            local alias = normKey(spec.aliases[i])
            if alias ~= "" then
                Registry._aliases[alias] = id
            end
        end
    end
    return true, id
end

function Registry.ResolveRole(rawRole)
    local key = normKey(rawRole)
    if key == "" then return "neutral" end
    local mapped = Registry._aliases[key]
    if mapped then return mapped end
    if Registry._roles[key] then return key end
    -- Substring fallback for compound archetype IDs (e.g. "pnc_raider_heavy", "dt_trader_guns")
    if string.find(key, "loot", 1, true) or string.find(key, "bandit", 1, true)
        or string.find(key, "raider", 1, true) or string.find(key, "marauder", 1, true)
    then
        return "looter"
    end
    if string.find(key, "trad", 1, true) or string.find(key, "merch", 1, true)
        or string.find(key, "vendor", 1, true) or string.find(key, "broker", 1, true)
    then
        return "trader"
    end
    if string.find(key, "medic", 1, true) or string.find(key, "doc", 1, true)
        or string.find(key, "nurse", 1, true)
    then
        return "medic"
    end
    if string.find(key, "guard", 1, true) or string.find(key, "soldi", 1, true)
        or string.find(key, "milit", 1, true) or string.find(key, "police", 1, true)
        or string.find(key, "patrol", 1, true)
    then
        return "guard"
    end
    if string.find(key, "scav", 1, true) or string.find(key, "wander", 1, true)
        or string.find(key, "roam", 1, true)
    then
        return "scavenger"
    end
    if string.find(key, "comp", 1, true) or string.find(key, "follower", 1, true) then
        return "companion"
    end
    if string.find(key, "colon", 1, true) or string.find(key, "settler", 1, true) then
        return "colonist"
    end
    return "neutral"
end

function Registry.GetRoleSpec(rawRole)
    local id = Registry.ResolveRole(rawRole)
    return Registry._roles[id] or Registry._roles["neutral"]
end

function Registry.ResolveVoiceRegister(rawRole, socialStyle, bondClass)
    local b = normKey(bondClass)
    if b == "enmity" or b == "rival" or b == "nemesis" then
        return "rough"
    end
    if b == "family" or b == "lover" then
        return "warm"
    end
    local spec = Registry.GetRoleSpec(rawRole)
    if spec and spec.voiceRegister then
        -- Neutral/colonist/companion still honor explicit warm/hostile social styles
        local id = spec.id
        local s = normKey(socialStyle)
        if id == "neutral" or id == "colonist" or id == "companion" or id == "scavenger" then
            if s == "hostile" or s == "aggressive" or s == "blunt" then return "rough" end
            if s == "warm" or s == "friendly" or s == "protective" then return "warm" end
            if s == "tactical" or s == "cold" then return "tactical" end
        end
        return spec.voiceRegister
    end
    return "guarded"
end

function Registry.GetChoiceBias(rawRole, strategy)
    local spec = Registry.GetRoleSpec(rawRole)
    if not spec or type(spec.choiceBias) ~= "table" then return 0 end
    local key = string.upper(tostring(strategy or ""))
    return tonumber(spec.choiceBias[key]) or 0
end

function Registry.GetTopicSeeds(rawRole)
    local spec = Registry.GetRoleSpec(rawRole)
    if not spec or type(spec.topicSeeds) ~= "table" then return {} end
    return spec.topicSeeds
end

-- Seed canonical cross-mod defaults (idempotent, extensible by any mod via RegisterRole).
local function registerDefaults()
    if Registry._defaultsLoaded == true then return end
    Registry._defaultsLoaded = true

    Registry.RegisterRole("looter", {
        voiceRegister = "rough",
        aliases = { "bandit", "raider", "marauder", "outlaw", "thug", "hostile" },
        choiceBias = {
            DISAGREE = 0.14,
            CHALLENGE = 0.16,
            DEFEND = 0.12,
            PROTECT_SOURCE = 0.12,
            DOUBLE_DOWN = 0.14,
            COMFORT = -0.12,
            APOLOGIZE = -0.14,
        },
        topicSeeds = {
            { motive = "INFORM", intent = "SHARE_GROUNDED_NEWS", speechAct = "INFORM", subject = "WORLD_GOSSIP", topic = "world_gossip", storyID = "convo.gossip.world" },
            { motive = "DISPUTE", intent = "SOCIAL_BANTER", speechAct = "CHAT", subject = "SOCIAL", topic = "thematic_social", storyID = "knowledge.gossip.exchange" },
        },
    })

    Registry.RegisterRole("trader", {
        voiceRegister = "mercantile",
        aliases = { "merchant", "vendor", "broker", "caravan", "shopkeeper" },
        choiceBias = {
            NEGOTIATE = 0.18,
            INFORM = 0.14,
            ASK_FOLLOWUP = 0.12,
            DEESCALATE = 0.12,
            REVEAL_SOURCE = 0.10,
            CHALLENGE = -0.12,
        },
        topicSeeds = {
            { motive = "INFORM", intent = "SHARE_GROUNDED_NEWS", speechAct = "INFORM", subject = "RADIO_GOSSIP", topic = "radio_gossip", storyID = "convo.gossip.radio" },
            { motive = "INFORM", intent = "SHARE_GROUNDED_NEWS", speechAct = "INFORM", subject = "WORLD_GOSSIP", topic = "world_gossip", storyID = "convo.gossip.world" },
        },
    })

    Registry.RegisterRole("guard", {
        voiceRegister = "tactical",
        aliases = { "soldier", "military", "police", "security", "patrol", "scout" },
        choiceBias = {
            CORROBORATE = 0.14,
            ACKNOWLEDGE = 0.12,
            DEFEND = 0.10,
            MEDIATE = 0.10,
            REROUTE = 0.12,
        },
        topicSeeds = {
            { motive = "INFORM", intent = "SHARE_GROUNDED_NEWS", speechAct = "INFORM", subject = "WORLD_GOSSIP", topic = "world_gossip", storyID = "convo.gossip.world" },
            { motive = "CHECK", intent = "SOCIAL_CHECKIN", speechAct = "ASK", subject = "WELLBEING", topic = "social_checkin" },
        },
    })

    Registry.RegisterRole("medic", {
        voiceRegister = "warm",
        aliases = { "doctor", "nurse", "healer", "surgeon" },
        choiceBias = {
            COMFORT = 0.18,
            AGREE = 0.10,
            MEDIATE = 0.14,
            VOLUNTEER = 0.14,
            CHALLENGE = -0.14,
        },
        topicSeeds = {
            { motive = "CHECK", intent = "SOCIAL_CHECKIN", speechAct = "ASK", subject = "WELLBEING", topic = "social_checkin" },
            { motive = "SOCIALIZE", intent = "SOCIAL_BANTER", speechAct = "CHAT", subject = "SOCIAL", topic = "thematic_social", storyID = "knowledge.gossip.exchange" },
        },
    })

    Registry.RegisterRole("companion", {
        voiceRegister = "warm",
        aliases = { "follower", "ally", "squadmate" },
        choiceBias = {
            COMFORT = 0.12,
            AGREE = 0.10,
            VOLUNTEER = 0.12,
            ASK_FOLLOWUP = 0.08,
        },
        topicSeeds = {
            { motive = "SOCIALIZE", intent = "SOCIAL_BANTER", speechAct = "CHAT", subject = "SOCIAL", topic = "thematic_social", storyID = "knowledge.gossip.exchange" },
            { motive = "SOCIALIZE", intent = "SOCIAL_BANTER", speechAct = "CHAT", subject = "MEDIA_GOSSIP", topic = "media_gossip", storyID = "convo.gossip.media" },
            { motive = "CHECK", intent = "SOCIAL_CHECKIN", speechAct = "ASK", subject = "WELLBEING", topic = "social_checkin" },
        },
    })

    Registry.RegisterRole("colonist", {
        voiceRegister = "warm",
        aliases = { "settler", "resident", "worker" },
        choiceBias = {
            AGREE = 0.08,
            ACKNOWLEDGE = 0.10,
            VOLUNTEER = 0.10,
            MEDIATE = 0.08,
        },
        topicSeeds = {
            { motive = "SOCIALIZE", intent = "SOCIAL_BANTER", speechAct = "CHAT", subject = "SOCIAL", topic = "thematic_social", storyID = "knowledge.gossip.exchange" },
            { motive = "INFORM", intent = "SHARE_GROUNDED_NEWS", speechAct = "INFORM", subject = "RADIO_GOSSIP", topic = "radio_gossip", storyID = "convo.gossip.radio" },
        },
    })

    Registry.RegisterRole("scavenger", {
        voiceRegister = "guarded",
        aliases = { "wanderer", "roamer", "drifter", "survivor" },
        choiceBias = {
            EXPRESS_UNCERTAINTY = 0.12,
            WITHDRAW = 0.10,
            ACKNOWLEDGE = 0.10,
            PROTECT_SOURCE = 0.10,
        },
        topicSeeds = {
            { motive = "INFORM", intent = "SHARE_GROUNDED_NEWS", speechAct = "INFORM", subject = "WORLD_GOSSIP", topic = "world_gossip", storyID = "convo.gossip.world" },
            { motive = "CHECK", intent = "SOCIAL_CHECKIN", speechAct = "ASK", subject = "WELLBEING", topic = "social_checkin" },
        },
    })

    Registry.RegisterRole("neutral", {
        voiceRegister = "guarded",
        aliases = { "independent", "civilian", "stranger" },
        choiceBias = {
            EXPRESS_UNCERTAINTY = 0.10,
            WITHDRAW = 0.10,
            ACKNOWLEDGE = 0.08,
            ASK_FOLLOWUP = 0.08,
        },
        topicSeeds = {
            { motive = "INFORM", intent = "SHARE_GROUNDED_NEWS", speechAct = "INFORM", subject = "WORLD_GOSSIP", topic = "world_gossip", storyID = "convo.gossip.world" },
            { motive = "CHECK", intent = "SOCIAL_CHECKIN", speechAct = "ASK", subject = "WELLBEING", topic = "social_checkin" },
        },
    })
end

registerDefaults()

return Registry
