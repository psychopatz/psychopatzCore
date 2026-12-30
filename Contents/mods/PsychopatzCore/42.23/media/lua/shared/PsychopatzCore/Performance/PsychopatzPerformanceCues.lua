-- Mod-agnostic declarative animation & semantic voice cue mapping for
-- Dialogue pools, beat roles, speech acts, and conversation branches.
-- Shared by PsychopatzCore portraits, ProjectHoomans live bodies, and DynamicTrading.
-- Kahlua2-safe Lua 5.1.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Performance = rawget(PsychopatzCore, "Performance") or {}

local Performance = PsychopatzCore.Performance
local Cues = Performance.Cues or {}
Performance.Cues = Cues

Cues.VERSION = 1

-- Role-specific cues (highest priority; extensible by mods via RegisterRoleCue).
local ROLE_CUES = {
    surrender_plea             = { bodyAnim = "surrender", portraitAnim = "surrender", durationMs = 5000, voiceEvent = "combat.surrender", allowInCombat = true },
    surrender_plea_open        = { bodyAnim = "surrender", portraitAnim = "surrender", durationMs = 5000, voiceEvent = "combat.surrender", allowInCombat = true },
    surrender_accept           = { bodyAnim = "stop",      portraitAnim = "stop",      durationMs = 2400, voiceEvent = "social.shout" },
    surrender_accept_reply     = { bodyAnim = "stop",      portraitAnim = "stop",      durationMs = 2400, voiceEvent = "social.shout" },
    thunder_strike_open        = { bodyAnim = "freeze",    portraitAnim = "shrug",     durationMs = 2000, voiceEvent = "combat.startle" },
    house_alarm_open           = { bodyAnim = "freeze",    portraitAnim = "shrug",     durationMs = 2200, voiceEvent = "combat.startle" },
    dark_indoors_open          = { bodyAnim = "stop",      portraitAnim = "stop",      durationMs = 2000, voiceEvent = "social.whisper" },
    weather_fog_open           = { bodyAnim = "stop",      portraitAnim = "stop",      durationMs = 2000, voiceEvent = "social.whisper" },
    freezing_exposure_open     = { voiceEvent = "mood.shiver" },
    weather_cold_open          = { voiceEvent = "mood.shiver" },
    weather_blizzard_open      = { voiceEvent = "mood.shiver" },
    catching_cold_open         = { voiceEvent = "respiratory.cough" },
    out_of_rain_open           = { bodyAnim = "thumbsup",  portraitAnim = "thumbsup",  durationMs = 2200, voiceEvent = "mood.relief" },
    dried_off_open             = { bodyAnim = "thumbsup",  portraitAnim = "thumbsup",  durationMs = 2200, voiceEvent = "mood.relief" },
    warmed_up_open             = { bodyAnim = "thumbsup",  portraitAnim = "thumbsup",  durationMs = 2200, voiceEvent = "mood.relief" },
    cooled_down_open           = { bodyAnim = "thumbsup",  portraitAnim = "thumbsup",  durationMs = 2200, voiceEvent = "mood.relief" },
    weather_cleared_open       = { bodyAnim = "yes",       portraitAnim = "yes",       durationMs = 2200, voiceEvent = "mood.relief" },
    wound_healed_open          = { bodyAnim = "thumbsup",  portraitAnim = "thumbsup",  durationMs = 2200, voiceEvent = "mood.relief" },
    fed_hydrated_open          = { bodyAnim = "thumbsup",  portraitAnim = "thumbsup",  durationMs = 2200, voiceEvent = "mood.relief" },
    rested_open                = { bodyAnim = "yes",       portraitAnim = "yes",       durationMs = 2200, voiceEvent = "mood.relief" },
    cold_recovered_open        = { bodyAnim = "thumbsup",  portraitAnim = "thumbsup",  durationMs = 2200, voiceEvent = "mood.relief" },
    panic_calmed_open          = { voiceEvent = "mood.relief" },
    dawn_survived_open         = { bodyAnim = "salute",    portraitAnim = "thumbsup",  durationMs = 2400, voiceEvent = "mood.relief" },
    light_restored_open        = { bodyAnim = "thumbsup",  portraitAnim = "thumbsup",  durationMs = 2200, voiceEvent = "mood.relief" },
    own_base_open              = { bodyAnim = "wavehi",    portraitAnim = "wavehi",    durationMs = 2400, voiceEvent = "mood.relief" },
    allied_base_open           = { bodyAnim = "wavehi",    portraitAnim = "wavehi",    durationMs = 2400, voiceEvent = "social.greet" },
    hostile_base_open          = { bodyAnim = "freeze",    portraitAnim = "no",        durationMs = 2200, voiceEvent = "social.whisper" },
    left_hostile_base_open     = { voiceEvent = "mood.relief" },
    reunion_open               = { bodyAnim = "wavehi",    portraitAnim = "wavehi",    durationMs = 2400, voiceEvent = "social.greet" },
    reunion_reply              = { bodyAnim = "wavehi",    portraitAnim = "wavehi",    durationMs = 2200, voiceEvent = "mood.relief" },
    territory_challenge_open   = { bodyAnim = "stop",      portraitAnim = "no",        durationMs = 2600, voiceEvent = "social.shout" },
    aid_reply_help             = { bodyAnim = "thumbsup",  portraitAnim = "thumbsup",  durationMs = 2200, voiceEvent = "mood.relief" },
    mourning_witness           = { bodyAnim = "salute",    portraitAnim = "no",        durationMs = 2400, voiceEvent = "mood.sigh" },
}

-- Pool-level cues (second priority; excludes compat pools automatically).
local POOL_CUES = {
    ["actor.opening.lead"]                    = { bodyAnim = "wavehi",   portraitAnim = "wavehi",   durationMs = 2400, voiceEvent = "social.greet" },
    ["semantic.farewell"]                     = { bodyAnim = "wavebye",  portraitAnim = "wavebye",  durationMs = 2400, voiceEvent = "social.farewell" },
    ["semantic.world.exposure.relief"]        = { bodyAnim = "thumbsup", portraitAnim = "thumbsup", durationMs = 2200, voiceEvent = "mood.relief" },
    ["semantic.needs.relief"]                 = { bodyAnim = "thumbsup", portraitAnim = "thumbsup", durationMs = 2200, voiceEvent = "mood.relief" },
    ["semantic.combat.injury.pain_reaction"]  = { voiceEvent = "injury.scratch" },
    ["semantic.combat.wound.received_beat"]   = { voiceEvent = "injury.scratch" },
    ["semantic.medical.distress.call"]        = { voiceEvent = "injury.generic" },
    ["semantic.progression.level_up"]         = { bodyAnim = "clap",     portraitAnim = "clap",     durationMs = 2400, voiceEvent = "mood.relief", companionSound = "EmoteClapping" },
}

-- Branch-level cues (third priority; great for DynamicTrading & structured policies).
local BRANCH_CUES = {
    TRADE_OPEN           = { bodyAnim = "thumbsup",   portraitAnim = "thumbsup",   durationMs = 2200, voiceEvent = "trade.open" },
    TRADE_DEAL           = { bodyAnim = "thumbsup",   portraitAnim = "thumbsup",   durationMs = 2200, voiceEvent = "trade.deal" },
    TRADE_GIFT           = { bodyAnim = "thankyou",   portraitAnim = "thankyou",   durationMs = 2400, voiceEvent = "mood.relief" },
    TRADE_REJECT         = { bodyAnim = "thumbsdown", portraitAnim = "thumbsdown", durationMs = 2200, voiceEvent = "trade.reject" },
    TRADE_WALKAWAY       = { bodyAnim = "wavebye",    portraitAnim = "wavebye",    durationMs = 2200, voiceEvent = "social.farewell" },
    HAGGLE               = { bodyAnim = "shrug",      portraitAnim = "shrug",      durationMs = 2200, voiceEvent = "trade.haggle" },
    HAGGLE_ACCEPTED      = { bodyAnim = "thumbsup",   portraitAnim = "thumbsup",   durationMs = 2200, voiceEvent = "trade.deal" },
    HAGGLE_COUNTER       = { bodyAnim = "shrug",      portraitAnim = "shrug",      durationMs = 2200, voiceEvent = "trade.haggle" },
    HAGGLE_REJECTED      = { bodyAnim = "no",         portraitAnim = "no",         durationMs = 2000, voiceEvent = "trade.reject" },
    HAGGLE_WALKAWAY      = { bodyAnim = "thumbsdown", portraitAnim = "thumbsdown", durationMs = 2400, voiceEvent = "social.tsk" },
    RENDEZVOUS_QUOTE     = { bodyAnim = "comehere",   portraitAnim = "comehere",   durationMs = 2200, voiceEvent = "trade.open" },
    RENDEZVOUS_ACCEPT    = { bodyAnim = "thumbsup",   portraitAnim = "thumbsup",   durationMs = 2200, voiceEvent = "mood.relief" },
    RENDEZVOUS_REFUSE    = { bodyAnim = "no",         portraitAnim = "no",         durationMs = 2200, voiceEvent = "social.tsk" },
    RENDEZVOUS_CANCEL    = { bodyAnim = "shrug",      portraitAnim = "shrug",      durationMs = 2000, voiceEvent = "mood.sigh" },
    TRADER_STOCK_QUERY   = { bodyAnim = "comehere",   portraitAnim = "comehere",   durationMs = 2200, voiceEvent = "trade.open" },
    TRADER_BUYING_POLICY = { bodyAnim = "yes",        portraitAnim = "yes",        durationMs = 2000, voiceEvent = "trade.open" },
    TRADER_RUMORS        = { bodyAnim = "yes",        portraitAnim = "yes",        durationMs = 2000, voiceEvent = "social.whisper" },
    TRADER_WHEREABOUTS   = { bodyAnim = "yes",        portraitAnim = "yes",        durationMs = 2000, voiceEvent = "social.whisper" },
    TRADER_WHO           = { bodyAnim = "wavehi",     portraitAnim = "wavehi",     durationMs = 2200, voiceEvent = "social.greet" },
    GUARD_REFERRAL       = { bodyAnim = "yes",        portraitAnim = "yes",        durationMs = 2200, voiceEvent = "social.beckon" },
    PLAYER_INTRODUCED    = { bodyAnim = "wavehi",     portraitAnim = "wavehi",     durationMs = 2200, voiceEvent = "social.greet" },
    TRADER_UNHANDLED     = { bodyAnim = "shrug",      portraitAnim = "shrug",      durationMs = 1800, voiceEvent = "mood.bored", deferToFeeling = true },
}

-- Speech-act / intent fallback cues (fourth priority; actor-agnostic).
local ACT_CUES = {
    GREET             = { bodyAnim = "wavehi",     portraitAnim = "wavehi",     durationMs = 2400, voiceEvent = "social.greet" },
    FAREWELL          = { bodyAnim = "wavebye",    portraitAnim = "wavebye",    durationMs = 2400, voiceEvent = "social.farewell" },
    DEPART            = { bodyAnim = "wavebye",    portraitAnim = "wavebye",    durationMs = 2400, voiceEvent = "social.farewell" },
    THANK             = { bodyAnim = "thankyou",   portraitAnim = "thankyou",   durationMs = 2400, voiceEvent = "mood.relief" },
    PRAISE            = { bodyAnim = "clap",       portraitAnim = "clap",       durationMs = 2400, voiceEvent = "mood.relief", companionSound = "EmoteClapping" },
    AGREE             = { bodyAnim = "yes",        portraitAnim = "yes",        durationMs = 2000, voiceEvent = "mood.relief" },
    ACCEPT            = { bodyAnim = "thumbsup",   portraitAnim = "thumbsup",   durationMs = 2200, voiceEvent = "mood.relief" },
    DISAGREE          = { bodyAnim = "no",         portraitAnim = "no",         durationMs = 2000, voiceEvent = "social.tsk" },
    REFUSE            = { bodyAnim = "thumbsdown", portraitAnim = "thumbsdown", durationMs = 2200, voiceEvent = "mood.sigh" },
    INSULT            = { bodyAnim = "insult",     portraitAnim = "insult",     durationMs = 2200, voiceEvent = "social.shout" },
    ANTAGONIZE        = { bodyAnim = "insult",     portraitAnim = "insult",     durationMs = 2200, voiceEvent = "social.shout" },
    THREATEN          = { bodyAnim = "stop",       portraitAnim = "stop",       durationMs = 2400, voiceEvent = "social.shout" },
    CLARIFY           = { bodyAnim = "shrug",      portraitAnim = "shrug",      durationMs = 2200, voiceEvent = "mood.bored", deferToFeeling = true },
    ASK_CLARIFICATION = { bodyAnim = "shrug",      portraitAnim = "shrug",      durationMs = 2200, voiceEvent = "mood.bored", deferToFeeling = true },
    FOLLOW            = { bodyAnim = "followme",   portraitAnim = "followme",   durationMs = 2200, voiceEvent = "social.beckon" },
    COME              = { bodyAnim = "comehere",   portraitAnim = "comehere",   durationMs = 2200, voiceEvent = "social.beckon" },
    STOP              = { bodyAnim = "stop",       portraitAnim = "stop",       durationMs = 2200, voiceEvent = "social.shout" },
    HALT              = { bodyAnim = "freeze",     portraitAnim = "freeze",     durationMs = 2200, voiceEvent = "social.shout" },
    SALUTE            = { bodyAnim = "salute",     portraitAnim = "salute",     durationMs = 2400, voiceEvent = "mood.relief" },
    SURRENDER         = { bodyAnim = "surrender",  portraitAnim = "surrender",  durationMs = 5000, voiceEvent = "combat.surrender", allowInCombat = true },
    COMFORT           = { bodyAnim = "thumbsup",   portraitAnim = "thumbsup",   durationMs = 2200, voiceEvent = "mood.relief", deferToFeeling = true },
    APOLOGIZE         = { bodyAnim = "shrug",      portraitAnim = "shrug",      durationMs = 2200, voiceEvent = "mood.sigh", deferToFeeling = true },
    TRADE             = { bodyAnim = "thumbsup",   portraitAnim = "thumbsup",   durationMs = 2200, voiceEvent = "trade.open" },
    HAGGLE            = { bodyAnim = "shrug",      portraitAnim = "shrug",      durationMs = 2200, voiceEvent = "trade.haggle" },
    INFORM            = { bodyAnim = "yes",        portraitAnim = "yes",        durationMs = 2000, voiceEvent = "social.whisper", deferToFeeling = true },
    ASK               = { bodyAnim = "shrug",      portraitAnim = "shrug",      durationMs = 2000, voiceEvent = "social.come_on", deferToFeeling = true },
    CHAT              = { bodyAnim = "yes",        portraitAnim = "yes",        durationMs = 2000, voiceEvent = "social.whisper", deferToFeeling = true },
}

-- Register-specific overrides give each archetype distinct base-game delivery
-- without requiring extra audio files.
local REGISTER_ACT_OVERRIDES = {
    GREET = {
        warm       = { bodyAnim = "wavehi",   portraitAnim = "wavehi",   durationMs = 2400, voiceEvent = "social.greet" },
        tactical   = { bodyAnim = "salute",   portraitAnim = "salute",   durationMs = 2200, voiceEvent = "social.whisper" },
        mercantile = { bodyAnim = "comehere", portraitAnim = "comehere", durationMs = 2200, voiceEvent = "trade.open" },
        rough      = { bodyAnim = "stop",     portraitAnim = "stop",     durationMs = 2200, voiceEvent = "social.tsk" },
        guarded    = { bodyAnim = "shrug",    portraitAnim = "shrug",    durationMs = 2000, voiceEvent = "social.whisper" },
    },
    FAREWELL = {
        tactical   = { bodyAnim = "salute",   portraitAnim = "salute",   durationMs = 2200, voiceEvent = "social.farewell" },
        rough      = { bodyAnim = "no",       portraitAnim = "no",       durationMs = 2000, voiceEvent = "social.tsk" },
    },
}

local function normalizeCue(raw)
    if type(raw) ~= "table" then return nil end
    local choreoEvent = raw.choreographyEvent
    if choreoEvent ~= nil then
        choreoEvent = tostring(choreoEvent)
        if choreoEvent == "" then choreoEvent = nil end
    end
    return {
        voiceEvent = raw.voiceEvent or raw.voice,
        voice = raw.voiceEvent or raw.voice,
        companionSound = raw.companionSound,
        bodyAnim = raw.bodyAnim or raw.anim,
        anim = raw.bodyAnim or raw.anim,
        portraitAnim = raw.portraitAnim or raw.bodyAnim or raw.anim,
        playerAnim = raw.playerAnim,
        playerEmote = raw.playerEmote or raw.bodyAnim or raw.anim,
        choreographyEvent = choreoEvent,
        choreographyContext = type(raw.choreographyContext) == "table" and raw.choreographyContext or nil,
        requiresPhysicalContact = raw.requiresPhysicalContact == true or (choreoEvent ~= nil),
        deferToFeeling = raw.deferToFeeling == true,
        durationMs = tonumber(raw.durationMs or raw.animDurationMs) or 2200,
        animDurationMs = tonumber(raw.durationMs or raw.animDurationMs) or 2200,
        allowInCombat = raw.allowInCombat == true,
    }
end

function Cues.IsCompatPool(poolID)
    local p = string.lower(tostring(poolID or ""))
    return p ~= "" and string.find(p, "compat", 1, true) ~= nil
end

function Cues.ResolveCue(spec)
    if type(spec) ~= "table" then return nil end
    local poolID = tostring(spec.poolID or "")
    if Cues.IsCompatPool(poolID) then return nil end

    -- Explicit inline cue override wins immediately.
    if spec.voiceEvent ~= nil or spec.voice ~= nil
        or spec.portraitAnim ~= nil or spec.bodyAnim ~= nil or spec.anim ~= nil
        or spec.choreographyEvent ~= nil
    then
        return normalizeCue(spec)
    end

    local role = tostring(spec.role or "")
    if role ~= "" and ROLE_CUES[role] then
        return normalizeCue(ROLE_CUES[role])
    end
    if poolID ~= "" and POOL_CUES[poolID] then
        return normalizeCue(POOL_CUES[poolID])
    end
    local branch = string.upper(tostring(spec.branch or ""))
    if branch ~= "" then
        if BRANCH_CUES[branch] then return normalizeCue(BRANCH_CUES[branch]) end
        if string.sub(branch, 1, 11) == "SOCIAL_ACT_" then
            local actKey = string.sub(branch, 12)
            if ACT_CUES[actKey] then return normalizeCue(ACT_CUES[actKey]) end
        end
    end
    local act = string.upper(tostring(spec.act or spec.speechAct or spec.intent or ""))
    if act ~= "" then
        local reg = string.lower(tostring(spec.voiceRegister or spec.register or ""))
        if reg ~= "" and REGISTER_ACT_OVERRIDES[act] and REGISTER_ACT_OVERRIDES[act][reg] then
            return normalizeCue(REGISTER_ACT_OVERRIDES[act][reg])
        end
        if ACT_CUES[act] then
            return normalizeCue(ACT_CUES[act])
        end
    end
    return nil
end

function Cues.RegisterRoleCue(role, cue)
    role = tostring(role or "")
    if role == "" or type(cue) ~= "table" then return false end
    ROLE_CUES[role] = cue
    return true
end

function Cues.RegisterPoolCue(poolID, cue)
    poolID = tostring(poolID or "")
    if poolID == "" or type(cue) ~= "table" then return false end
    POOL_CUES[poolID] = cue
    return true
end

function Cues.RegisterBranchCue(branch, cue)
    branch = string.upper(tostring(branch or ""))
    if branch == "" or type(cue) ~= "table" then return false end
    BRANCH_CUES[branch] = cue
    return true
end

function Cues.RegisterActCue(act, cue)
    act = string.upper(tostring(act or ""))
    if act == "" or type(cue) ~= "table" then return false end
    ACT_CUES[act] = cue
    return true
end

return Cues
