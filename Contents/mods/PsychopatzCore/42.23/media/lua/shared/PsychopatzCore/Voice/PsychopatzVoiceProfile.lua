-- Mod-agnostic deterministic voice identity & profile derivation.
-- Shared across ProjectHoomans, DynamicTrading (DTAbstract/DTLive),
-- PsychopatzCore portraits, and PsychopatzVoiceGateway (PBrainZ TTS).
-- Kahlua2-safe Lua 5.1.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Voice = rawget(PsychopatzCore, "Voice") or {}

local Voice = PsychopatzCore.Voice
local Profile = Voice.Profile or {}
Voice.Profile = Profile

Profile.VERSION = 1
Profile.DEFAULT_SOUND = "ShoutHey"

-- Audible NPC pitch bounds without sounding unnatural.
Profile.FEMALE_PITCH_MIN = -8
Profile.FEMALE_PITCH_MAX = 18
Profile.MALE_PITCH_MIN = -18
Profile.MALE_PITCH_MAX = 8

-- Local player descriptor pitch clamp (Build 42).
Profile.PLAYER_MIN_PITCH = -48
Profile.PLAYER_MAX_PITCH = 48

local FALLBACK_STYLES = {
    female = {
        { prefix = "VoiceFemale", voiceType = 0, name = "Kate" },
        { prefix = "VoiceFemale", voiceType = 1, name = "Casey-Jo" },
        { prefix = "VoiceFemale", voiceType = 2, name = "Maryanne" },
        { prefix = "VoiceFemale", voiceType = 3, name = "Janine" },
    },
    male = {
        { prefix = "VoiceMale", voiceType = 0, name = "Bob" },
        { prefix = "VoiceMale", voiceType = 1, name = "Hank" },
        { prefix = "VoiceMale", voiceType = 2, name = "James" },
        { prefix = "VoiceMale", voiceType = 3, name = "Chris" },
    },
}

local PROFILE_BY_BODY = setmetatable({}, { __mode = "k" })

local function callMethod(target, method, ...)
    if not target or type(target[method]) ~= "function" then return nil end
    local ok, value = pcall(target[method], target, ...)
    return ok and value or nil
end

local function trim(value)
    local s = tostring(value or "")
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    return s
end

-- Deterministic 31-bit string hash (Kahlua2-safe; no bitwise ops required).
function Profile.HashString(text)
    local s = tostring(text or "")
    local h = 2166136261 % 2147483647
    for i = 1, #s do
        h = (h * 33 + string.byte(s, i)) % 2147483647
    end
    if h <= 0 then h = 1 end
    return h
end

function Profile.NormalizeSeed(seed, fallback)
    local numeric = tonumber(seed)
    if numeric ~= nil then
        local floored = math.floor(math.abs(numeric))
        if floored > 0 then return floored end
    end
    local key = trim(seed)
    if key == "" then key = trim(fallback) end
    if key == "" then key = "pc_voice" end
    return Profile.HashString(key)
end

function Profile.HashIndex(seed, salt, count)
    count = math.floor(tonumber(count) or 1)
    if count <= 1 then return 1 end
    local h = Profile.HashString(tostring(seed or 1) .. ":" .. tostring(salt or ""))
    return (h % count) + 1
end

function Profile.HashRange(seed, salt, minVal, maxVal)
    local lo = math.floor(tonumber(minVal) or 0)
    local hi = math.floor(tonumber(maxVal) or lo)
    if hi <= lo then return lo end
    local span = (hi - lo) + 1
    local h = Profile.HashString(tostring(seed or 1) .. ":" .. tostring(salt or ""))
    return lo + (h % span)
end

local function parseSlot(slot)
    local raw = trim(slot)
    if raw == "" then return nil, nil end
    local prefix, typeStr = string.match(raw, "^([^:]+):(%d+)$")
    if prefix and typeStr then
        local vt = math.max(0, math.min(3, math.floor(tonumber(typeStr) or 0)))
        return prefix, vt
    end
    return nil, nil
end

local function readStyle(style)
    if not style then return nil end
    local prefix = callMethod(style, "getPrefix")
    if not prefix or prefix == "" then return nil end
    local voiceType = tonumber(callMethod(style, "getVoiceType")) or 0
    local bodyTypeDefault = tonumber(callMethod(style, "getBodyTypeDefault")) or 0
    local name = callMethod(style, "getName")
    return {
        prefix = tostring(prefix),
        voiceType = math.max(0, math.min(3, math.floor(voiceType))),
        bodyTypeDefault = math.floor(bodyTypeDefault),
        name = tostring(name or prefix),
    }
end

function Profile.GetStyles(isFemale)
    local result = {}
    local wantedPrefix = isFemale and "VoiceFemale" or "VoiceMale"
    local wantedBodyType = isFemale and 1 or 2
    local styles = getAllVoiceStyles and getAllVoiceStyles() or nil
    if styles and styles.size and styles.get then
        for i = 0, styles:size() - 1 do
            local style = readStyle(styles:get(i))
            if style and (
                style.bodyTypeDefault == wantedBodyType
                or (style.bodyTypeDefault == 0 and style.prefix == wantedPrefix)
            ) then
                result[#result + 1] = style
            end
        end
    end
    if #result > 0 then return result end
    return FALLBACK_STYLES[isFemale and "female" or "male"]
end

local function resolveGender(actor, body)
    if type(actor) == "table" then
        if actor.isFemale ~= nil then return actor.isFemale == true end
        if type(actor.identity) == "table" and actor.identity.isFemale ~= nil then
            return actor.identity.isFemale == true
        end
        if type(actor.appearance) == "table" and actor.appearance.isFemale ~= nil then
            return actor.appearance.isFemale == true
        end
        local gender = string.lower(tostring(actor.gender or ""))
        if gender == "female" or gender == "f" then return true end
        if gender == "male" or gender == "m" then return false end
    end
    local bodyFemale = callMethod(body, "isFemale")
    if bodyFemale ~= nil then return bodyFemale == true end
    return false
end

local function resolveActorID(actor, body)
    if type(actor) == "table" then
        local id = actor.actorID or actor.actorId or actor.npcUUID
            or actor.npcID or actor.speakerID or actor.id
        local s = trim(id)
        if s ~= "" then return s end
    end
    local modData = callMethod(body, "getModData")
    if type(modData) == "table" then
        local uuid = trim(modData.PC_ActorID or modData.PNC_UUID)
        if uuid ~= "" then return uuid end
    end
    return nil
end

local function resolveSeed(actor, body, actorID)
    local rawSeed = nil
    if type(actor) == "table" then
        rawSeed = actor.identitySeed
            or (type(actor.identity) == "table" and actor.identity.seed)
            or actor.seed
    end
    return Profile.NormalizeSeed(rawSeed, actorID or "pc_voice")
end

local function resolveRegister(actor, opts)
    if type(opts) == "table" and trim(opts.voiceRegister or opts.register) ~= "" then
        return string.lower(trim(opts.voiceRegister or opts.register))
    end
    if type(actor) == "table" then
        local reg = actor.voiceRegister or actor.register
            or (type(actor.voiceProfile) == "table" and actor.voiceProfile.register)
        if trim(reg) ~= "" then return string.lower(trim(reg)) end
        local role = actor.roleID or actor.traderRole or actor.role
            or (type(actor.persona) == "table" and actor.persona.role)
        local VPR = PsychopatzCore.ConvoEngine
            and PsychopatzCore.ConvoEngine.VoiceProfileRegistry
        if role and VPR and type(VPR.ResolveVoiceRegister) == "function" then
            return VPR.ResolveVoiceRegister(role, actor.socialStyle, actor.bondClass)
        end
    end
    return "guarded"
end

local function resolveOverride(actor, opts)
    if type(opts) == "table" and type(opts.voiceProfile) == "table" then
        return opts.voiceProfile
    end
    if type(actor) == "table" and type(actor.voiceProfile) == "table" then
        return actor.voiceProfile
    end
    return nil
end

local function buildProfile(actor, body, opts)
    local isFemale = resolveGender(actor, body)
    local genderKey = isFemale and "female" or "male"
    local actorID = resolveActorID(actor, body)
    local seed = resolveSeed(actor, body, actorID)
    local register = resolveRegister(actor, opts)
    local styles = Profile.GetStyles(isFemale)
    local styleIndex = Profile.HashIndex(seed, "voice:style:" .. genderKey, #styles)
    local style = styles[styleIndex] or styles[1]

    local pitchMin = isFemale and Profile.FEMALE_PITCH_MIN or Profile.MALE_PITCH_MIN
    local pitchMax = isFemale and Profile.FEMALE_PITCH_MAX or Profile.MALE_PITCH_MAX
    local pitch = Profile.HashRange(seed, "voice:pitch:" .. genderKey, pitchMin, pitchMax)
    local prefix = style.prefix
    local voiceType = style.voiceType
    local name = style.name

    -- Honor explicit authored/persisted override when present.
    local override = resolveOverride(actor, opts)
    if override then
        local oPrefix, oType = parseSlot(override.slot)
        if oPrefix then
            prefix = oPrefix
            voiceType = oType
        else
            if trim(override.prefix) ~= "" then prefix = trim(override.prefix) end
            if tonumber(override.voiceType) ~= nil then
                voiceType = math.max(0, math.min(3, math.floor(tonumber(override.voiceType))))
            end
        end
        if tonumber(override.pitch) ~= nil then
            pitch = math.max(
                Profile.PLAYER_MIN_PITCH,
                math.min(Profile.PLAYER_MAX_PITCH, math.floor(tonumber(override.pitch)))
            )
        end
        if trim(override.name) ~= "" then name = trim(override.name) end
    end

    local slot = prefix .. ":" .. tostring(voiceType)
    return {
        seed = seed,
        actorID = actorID,
        isFemale = isFemale,
        gender = genderKey,
        name = name,
        prefix = prefix,
        voiceType = voiceType,
        pitch = pitch,
        register = register,
        slot = slot,
        cacheKey = tostring(seed)
            .. ":" .. genderKey
            .. ":" .. slot
            .. ":" .. tostring(pitch)
            .. ":" .. register,
    }
end

function Profile.GetForActor(actor, body, opts)
    if not actor and not body then return nil end
    local cached = body and PROFILE_BY_BODY[body] or nil
    local actorID = resolveActorID(actor, body)
    local seed = resolveSeed(actor, body, actorID)
    local isFemale = resolveGender(actor, body)
    local hasExplicit = type(actor) == "table" and (
        actor.identitySeed ~= nil
        or actor.isFemale ~= nil
        or actor.voiceProfile ~= nil
    )
    if cached and not hasExplicit and not (type(opts) == "table" and opts.voiceProfile) then
        return cached
    end
    local override = resolveOverride(actor, opts)
    if cached and not override
        and cached.seed == seed
        and cached.isFemale == isFemale
    then
        return cached
    end
    local fresh = buildProfile(actor, body, opts)
    if cached and cached.cacheKey == fresh.cacheKey then
        return cached
    end
    if body then PROFILE_BY_BODY[body] = fresh end
    return fresh
end

local function currentPlayer()
    if getSpecificPlayer then
        local p = getSpecificPlayer(0)
        if p then return p end
    end
    if getPlayer then
        local ok, p = pcall(getPlayer)
        if ok then return p end
    end
    return nil
end

function Profile.GetForPlayer(message, player)
    player = player or currentPlayer()
    if not player then return nil end
    local descriptor = callMethod(player, "getDescriptor")
    local descFemale = callMethod(descriptor, "isFemale")
    local female = descFemale ~= nil and (descFemale == true)
        or (callMethod(player, "isFemale") == true)
    local rawPrefix = trim(
        callMethod(descriptor, "getVoicePrefix") or callMethod(player, "getVoicePrefix")
    )
    local prefix = (rawPrefix == "VoiceFemale" or rawPrefix == "VoiceMale")
        and rawPrefix
        or (female and "VoiceFemale" or "VoiceMale")
    local vt = tonumber(
        callMethod(descriptor, "getVoiceType") or callMethod(player, "getVoiceType")
    )
    vt = math.max(0, math.min(3, math.floor(vt or 0)))
    local pitch = tonumber(
        callMethod(descriptor, "getVoicePitch") or callMethod(player, "getVoicePitch")
    ) or 0
    pitch = math.max(Profile.PLAYER_MIN_PITCH, math.min(Profile.PLAYER_MAX_PITCH, pitch))

    local id = trim(message and (message.playerUUID or message.speakerID))
    if id == "" or id == "unbound" or id == "unbound-player" then
        id = trim(callMethod(player, "getUsername"))
        if id == "" then id = trim(callMethod(player, "getOnlineID")) end
    end
    if id == "" then return nil end

    return {
        speaker_id = id,
        speaker_kind = "player",
        player_uuid = id,
        slot = prefix .. ":" .. tostring(vt),
        pitch = math.floor(pitch + (pitch >= 0 and 0.5 or -0.5)),
        prefix = prefix,
        voiceType = vt,
        isFemale = female,
        gender = female and "female" or "male",
    }
end

function Profile.ToTTSBinding(profile, actorID)
    if type(profile) ~= "table" then return nil end
    if profile.speaker_kind == "player" then
        return {
            speaker_id = profile.speaker_id or profile.player_uuid,
            speaker_kind = "player",
            player_uuid = profile.player_uuid or profile.speaker_id,
            slot = profile.slot,
            pitch = tonumber(profile.pitch) or 0,
        }
    end
    local id = trim(actorID or profile.actorID)
    local slot = trim(profile.slot)
    if id == "" or slot == "" then return nil end
    return {
        npc_uuid = id,
        slot = slot,
        pitch = tonumber(profile.pitch) or 0,
    }
end

function Profile.ResolveAlias(profile, sound)
    local alias = trim(sound)
    if alias == "" then alias = Profile.DEFAULT_SOUND end
    -- Already a full vanilla VoiceMale/VoiceFemale or custom prefixed sound ID.
    if string.sub(alias, 1, 5) == "Voice"
        or string.sub(alias, 1, 8) == "PCVoice_"
        or string.sub(alias, 1, 4) == "PNC_"
        or string.sub(alias, 1, 10) == "MaleZombie"
        or string.sub(alias, 1, 12) == "FemaleZombie"
    then
        return alias
    end
    local prefix = (type(profile) == "table" and trim(profile.prefix)) or "VoiceMale"
    if prefix == "" then prefix = "VoiceMale" end
    return prefix .. alias
end

function Profile.Reset()
    PROFILE_BY_BODY = setmetatable({}, { __mode = "k" })
end

if Events and Events.OnResetLua then
    Events.OnResetLua.Add(Profile.Reset)
end

return Profile
