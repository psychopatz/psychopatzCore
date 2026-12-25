-- Promoted Core Audio Debug Model (formerly PNC_AudioDebugModel).
-- Powered directly by PsychopatzCore.Voice.* and PsychopatzCore.Performance.*
-- so both ProjectHoomans and standalone DynamicTrading share one debug backend.
-- Kahlua2-safe Lua 5.1.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
require "PsychopatzCore/Voice/PsychopatzVoiceProfile"
require "PsychopatzCore/Voice/PsychopatzVoiceCatalog"
require "PsychopatzCore/Voice/PsychopatzVoicePlayback"
require "PsychopatzCore/Performance/PsychopatzPerformanceCues"
require "PsychopatzCore/Performance/PsychopatzPerformancePipeline"

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.AudioDebug = PsychopatzCore.AudioDebug or {}

local Model = PsychopatzCore.AudioDebug
local Voice = PsychopatzCore.Voice
local Profile = Voice.Profile
local Catalog = Voice.Catalog
local Playback = Voice.Playback
local Pipeline = PsychopatzCore.Performance.Pipeline

Model.MIN_VOICE_TYPE = 0
Model.MAX_VOICE_TYPE = 3
Model.MIN_PITCH = -100
Model.MAX_PITCH = 100
Model.SURFACE_ID = "pc_audio_debug_performance"

local function call(object, method, ...)
    if not object then return nil end
    local lookupOK, fn = pcall(function() return object[method] end)
    if not lookupOK or type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn, object, ...)
    return ok and value or nil
end

local function staticCall(class, method, ...)
    if not class then return nil end
    local lookupOK, fn = pcall(function() return class[method] end)
    if not lookupOK or type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn, ...)
    return ok and value or nil
end

local function listValues(list)
    local result = {}
    local size = call(list, "size")
    if not size or not list then return result end
    for index = 0, (tonumber(size) or 0) - 1 do
        local value = call(list, "get", index)
        if value ~= nil then result[#result + 1] = value end
    end
    return result
end

local function clamp(value, minimum, maximum)
    value = tonumber(value) or minimum
    return math.max(minimum, math.min(maximum, value))
end

local function lower(value)
    return string.lower(tostring(value or ""))
end

local function addUnique(list, index, entry)
    local key = tostring(entry.suffix or "")
    if key == "" or index[key] then return false end
    index[key] = true
    list[#list + 1] = entry
    return true
end

local FALLBACK_STYLES = {
    { name = "Kate", prefix = "VoiceFemale", voiceType = 0, bodyTypeDefault = 1 },
    { name = "Casey-Jo", prefix = "VoiceFemale", voiceType = 1, bodyTypeDefault = 1 },
    { name = "Maryanne", prefix = "VoiceFemale", voiceType = 2, bodyTypeDefault = 1 },
    { name = "Janine", prefix = "VoiceFemale", voiceType = 3, bodyTypeDefault = 1 },
    { name = "Bob", prefix = "VoiceMale", voiceType = 0, bodyTypeDefault = 2 },
    { name = "Hank", prefix = "VoiceMale", voiceType = 1, bodyTypeDefault = 2 },
    { name = "James", prefix = "VoiceMale", voiceType = 2, bodyTypeDefault = 2 },
    { name = "Chris", prefix = "VoiceMale", voiceType = 3, bodyTypeDefault = 2 },
}

local BASE_VOICE_SUFFIXES = {
    { "MeleeStab", "Combat" },
    { "MeleeStabOnGround", "Combat" },
    { "MeleeAttackHeavy", "Combat" },
    { "MeleeAttack", "Combat" },
    { "MeleeShove", "Combat" },
    { "MeleeStomp", "Combat" },
    { "PainFromBite", "Pain" },
    { "PainFromScratch", "Pain" },
    { "PainFromLacerate", "Pain" },
    { "PainFromGlassCut", "Pain" },
    { "PainFromFallHigh", "Pain" },
    { "PainFromFallLow", "Pain" },
    { "PainFromHitBlunt", "Pain" },
    { "PainFromRunIntoWall", "Pain" },
    { "PainMoodle", "Pain" },
    { "ShoutHey", "Callout" },
    { "ShoutMegaphoneHey", "Callout" },
    { "WhisperHey", "Callout" },
    { "WhisperPsst", "Callout" },
    { "WhisperMegaphoneHey", "Callout" },
    { "WhisperMegaphonePsst", "Callout" },
    { "LureTsk", "Callout" },
    { "LureCmon", "Callout" },
    { "SneezeLight", "Respiratory" },
    { "SneezeHeavy", "Respiratory" },
    { "Cough", "Respiratory" },
    { "MuffledCough", "Respiratory" },
    { "DrunkHic", "Respiratory" },
    { "DeathAlone", "Death" },
    { "DeathEaten", "Death" },
    { "DeathFall", "Death" },
    { "JumpLow", "Effort" },
    { "JumpHigh", "Effort" },
    { "ClimbWindow", "Effort" },
    { "Exercise", "Effort" },
    { "FreezeShiver", "Effort" },
    { "CorpseDragging", "Effort" },
    { "CorpseHighEffort", "Effort" },
    { "CorpseLowEffort", "Effort" },
    { "ApplyBandage", "Action" },
    { "Vomit", "Action" },
    { "Sleep", "Action" },
    { "Smoke", "Action" },
    { "SighBored", "Mood" },
    { "SighReliefed", "Mood" },
    { "SighSad", "Mood" },
}

-- Unified Performance & Portrait test presets (100% base-game Build 42).
Model.PERFORMANCE_PRESETS = {
    { id = "act.greet",        label = "Greet (Register-Aware)", category = "Social",   act = "GREET",        anim = "wavehi" },
    { id = "act.farewell",     label = "Farewell",               category = "Social",   act = "FAREWELL",     anim = "wavebye" },
    { id = "act.thank",        label = "Thank You",              category = "Social",   act = "THANK",        anim = "thankyou" },
    { id = "act.praise",       label = "Praise (+Clapping SFX)", category = "Social",   act = "PRAISE",       anim = "clap", companionSound = "EmoteClapping" },
    { id = "act.salute",       label = "Salute",                 category = "Social",   act = "SALUTE",       anim = "salute" },
    { id = "act.insult",       label = "Insult / Threat",        category = "Social",   act = "INSULT",       anim = "insult" },
    { id = "act.follow",       label = "Follow Me",              category = "Social",   act = "FOLLOW",       anim = "followme" },
    { id = "act.comehere",     label = "Come Here",              category = "Social",   act = "COME",         anim = "comehere" },
    { id = "act.stop",         label = "Stop / Halt",            category = "Social",   act = "STOP",         anim = "stop" },
    { id = "act.freeze",       label = "Freeze (Stealth)",       category = "Social",   act = "HALT",         anim = "freeze" },
    { id = "act.surrender",    label = "Surrender Plea",         category = "Combat",   act = "SURRENDER",    anim = "surrender" },
    { id = "trade.open",       label = "Trade Open",             category = "Trade",    branch = "TRADE_OPEN",   voiceEvent = "trade.open",   anim = "comehere" },
    { id = "trade.deal",       label = "Trade Deal",             category = "Trade",    branch = "TRADE_DEAL",   voiceEvent = "trade.deal",   anim = "thumbsup" },
    { id = "trade.reject",     label = "Trade Reject",           category = "Trade",    branch = "TRADE_REJECT", voiceEvent = "trade.reject", anim = "thumbsdown" },
    { id = "trade.haggle",     label = "Trade Haggle",           category = "Trade",    branch = "HAGGLE",       voiceEvent = "trade.haggle", anim = "shrug" },
    { id = "respiratory.cough", label = "Cough (Mask-Aware)",    category = "Medical",  voiceEvent = "respiratory.cough", anim = "shrug" },
    { id = "injury.bite",      label = "Pain: Bite",             category = "Injury",   voiceEvent = "injury.bite",       anim = "no" },
    { id = "injury.blunt",     label = "Pain: Blunt Hit",        category = "Injury",   voiceEvent = "injury.blunt",      anim = "no" },
    { id = "death.alone",      label = "Death: Alone / Cut-Off", category = "Death",    voiceEvent = "death.alone",       anim = "no", isDeath = true, deathCause = "alone" },
    { id = "death.eaten",      label = "Death: Eaten by Zeds",   category = "Death",    voiceEvent = "death.eaten",       anim = "no", isDeath = true, deathCause = "eaten" },
    { id = "death.fall",       label = "Death: Fatal Fall",      category = "Death",    voiceEvent = "death.fall",        anim = "no", isDeath = true, deathCause = "fall" },
}

Model.CHANNELS = {
    { id = "in_person",  label = "In-Person",          isRadio = false, muffled = false, sneaking = false, signalQuality = nil },
    { id = "radio_good", label = "Radio (Clean)",      isRadio = true,  muffled = false, sneaking = false, signalQuality = 0.9 },
    { id = "radio_poor", label = "Radio (Poor / Zap)", isRadio = true,  muffled = false, sneaking = false, signalQuality = 0.2 },
    { id = "muffled",    label = "Muffled (Gas Mask)", isRadio = false, muffled = true,  sneaking = false, signalQuality = nil },
    { id = "stealth",    label = "Stealth Downgrade",  isRadio = false, muffled = false, sneaking = true,  signalQuality = nil },
}

Model.REGISTERS = { "warm", "mercantile", "tactical", "rough", "guarded" }

local function readStyle(style)
    local prefix = call(style, "getPrefix")
    local name = call(style, "getName")
    local voiceType = call(style, "getVoiceType")
    local bodyTypeDefault = call(style, "getBodyTypeDefault")
    if not prefix or tostring(prefix) == "" then return nil end
    return {
        name = tostring(name or prefix),
        prefix = tostring(prefix),
        voiceType = math.floor(clamp(voiceType, Model.MIN_VOICE_TYPE, Model.MAX_VOICE_TYPE)),
        bodyTypeDefault = math.floor(tonumber(bodyTypeDefault) or 0),
    }
end

local function _compareSort1(left, right)
    return lower(left.name) < lower(right.name)
end

function Model.GetVoiceStyles()
    if Model.voiceStyles then return Model.voiceStyles end
    local styles = {}
    local raw = getAllVoiceStyles and getAllVoiceStyles() or nil
    for _, style in ipairs(listValues(raw)) do
        local value = readStyle(style)
        if value then styles[#styles + 1] = value end
    end
    if #styles == 0 then
        for _, style in ipairs(FALLBACK_STYLES) do
            styles[#styles + 1] = {
                name = style.name,
                prefix = style.prefix,
                voiceType = style.voiceType,
                bodyTypeDefault = style.bodyTypeDefault,
            }
        end
    end
    PC_Util.sort(styles, _compareSort1)
    Model.voiceStyles = styles
    return styles
end

local function _compareSort2(left, right)
    if left.category == right.category then
        return left.suffix < right.suffix
    end
    return left.category < right.category
end

function Model.GetVoiceEvents()
    if Model.voiceEvents then return Model.voiceEvents end
    local events = {}
    local index = {}
    for _, definition in ipairs(BASE_VOICE_SUFFIXES) do
        addUnique(events, index, {
            suffix = definition[1],
            category = definition[2],
        })
    end
    local catalogEvents = Catalog and Catalog.All and Catalog.All() or {}
    for eventID, definition in pairs(catalogEvents) do
        local suffix = definition and definition.suffix
        if suffix and index[tostring(suffix)] then
            for _, event in ipairs(events) do
                if event.suffix == tostring(suffix) then
                    event.semanticID = tostring(eventID)
                    break
                end
            end
        end
    end
    PC_Util.sort(events, _compareSort2)
    Model.voiceEvents = events
    return events
end

function Model.GetCurrentPlayer()
    if getSpecificPlayer then
        local player = getSpecificPlayer(0)
        if player then return player end
    end
    if getPlayer then
        local ok, player = pcall(getPlayer)
        if ok and player then return player end
    end
    return nil
end

function Model.GetPlayerVoiceState(player)
    player = player or Model.GetCurrentPlayer()
    local descriptor = player and call(player, "getDescriptor") or nil
    local prefix = tostring(
        call(descriptor, "getVoicePrefix")
            or call(player, "getVoicePrefix")
            or "VoiceMale"
    )
    if prefix ~= "VoiceFemale" and prefix ~= "VoiceMale" then
        prefix = "VoiceMale"
    end
    local voiceType = math.floor(clamp(
        call(descriptor, "getVoiceType") or call(player, "getVoiceType"),
        Model.MIN_VOICE_TYPE,
        Model.MAX_VOICE_TYPE
    ))
    local pitch = clamp(
        call(descriptor, "getVoicePitch") or call(player, "getVoicePitch"),
        Model.MIN_PITCH,
        Model.MAX_PITCH
    )
    local styleIndex = 1
    for index, style in ipairs(Model.GetVoiceStyles()) do
        if style.prefix == prefix and style.voiceType == voiceType then
            styleIndex = index
            break
        end
    end
    return {
        prefix = prefix,
        voiceType = voiceType,
        pitch = pitch,
        styleIndex = styleIndex,
    }
end

function Model.BuildVoiceProfile(style, voiceType, pitch, register)
    style = style or Model.GetVoiceStyles()[1] or FALLBACK_STYLES[1]
    local vt = math.floor(clamp(
        voiceType == nil and style.voiceType or voiceType,
        Model.MIN_VOICE_TYPE,
        Model.MAX_VOICE_TYPE
    ))
    local p = clamp(pitch, Model.MIN_PITCH, Model.MAX_PITCH)
    local prefix = tostring(style.prefix or "VoiceMale")
    local isFemale = prefix == "VoiceFemale"
    return {
        seed = 42,
        actorID = "pc_audio_debug_actor",
        name = tostring(style.name or prefix),
        prefix = prefix,
        voiceType = vt,
        pitch = p,
        isFemale = isFemale,
        gender = isFemale and "female" or "male",
        register = tostring(register or "warm"),
        slot = prefix .. ":" .. tostring(vt),
    }
end

function Model.PlayDialogue(player, event, profile)
    if not player then return 0, "player_unavailable" end
    if not event or not event.suffix then return 0, "voice_event_unavailable" end
    Model.StopSFX()
    local ok, handle = pcall(Playback.PlayPreview, player, event.suffix, profile)
    if not ok or not handle or handle == 0 then
        return 0, "voice_play_failed"
    end
    return handle, nil
end

function Model.StopDialogue(player)
    if not player or not Playback or type(Playback.Stop) ~= "function" then
        return false
    end
    local ok, stopped = pcall(Playback.Stop, player)
    return ok and stopped == true
end

function Model.PlayPerformancePreset(preset, profile, channel, portrait)
    if type(preset) ~= "table" then return false, "preset_unavailable" end
    Model.StopSFX()
    channel = type(channel) == "table" and channel or Model.CHANNELS[1]
    local Cues = PsychopatzCore.Performance.Cues
    local resolved = Cues and Cues.ResolveCue({
        act = preset.act,
        branch = preset.branch,
        voiceEvent = preset.voiceEvent,
        portraitAnim = preset.anim,
        voiceRegister = profile and profile.register,
    }) or nil
    local anim = (resolved and resolved.portraitAnim) or preset.anim
    local voiceEvent = (resolved and resolved.voiceEvent) or preset.voiceEvent or "social.whisper"
    local companion = preset.companionSound or (resolved and resolved.companionSound)

    if channel.sneaking and (voiceEvent == "social.greet" or voiceEvent == "social.farewell" or voiceEvent == "social.shout") then
        voiceEvent = "social.whisper"
    end

    if portrait and anim and type(portrait.playAnimation) == "function" then
        pcall(portrait.playAnimation, portrait, anim, 2400)
    end

    if preset.isDeath then
        local handle = Playback.PlayPortrait(profile, Catalog.ResolveDeathEvent(preset.deathCause), {
            profile = profile,
            surfaceID = Model.SURFACE_ID,
            actorID = profile.actorID,
            channelMedium = channel.isRadio and "radio" or "in_person",
            isRadio = channel.isRadio,
            signalQuality = channel.isRadio and 0.1 or nil,
            priority = Catalog.PRIORITY_CRITICAL,
        })
        return handle ~= nil and handle ~= 0, voiceEvent .. " [" .. tostring(anim or "none") .. "]"
    end

    local handle, _, reason = Playback.PlayPortrait(profile, voiceEvent, {
        profile = profile,
        surfaceID = Model.SURFACE_ID,
        actorID = profile.actorID,
        channelMedium = channel.isRadio and "radio" or "in_person",
        isRadio = channel.isRadio,
        muffled = channel.muffled,
        signalQuality = channel.signalQuality,
        companionSound = companion,
        priority = Catalog.PRIORITY_CRITICAL,
    })
    local ok = handle ~= nil and handle ~= 0
    return ok, ok and (voiceEvent .. " [" .. tostring(anim or "none") .. "]") or tostring(reason or "play_failed")
end

function Model.StopPerformance()
    if Pipeline and type(Pipeline.StopSurface) == "function" then
        pcall(Pipeline.StopSurface, Model.SURFACE_ID)
    end
end

local function getSFXClass()
    return GameSounds
end

function Model.InvalidateSFXCatalog()
    Model.sfxCatalog = nil
    Model.sfxCategories = nil
end

local function _compareSort3(left, right)
    return lower(left.name) < lower(right.name)
end

function Model.GetSFXCatalog()
    if Model.sfxCatalog then return Model.sfxCatalog end
    local sounds = {}
    local index = {}
    local categories = staticCall(getSFXClass(), "getCategories")
    for _, category in ipairs(listValues(categories)) do
        local categoryName = tostring(category or "")
        if categoryName ~= "" then
            local rawSounds = staticCall(getSFXClass(), "getSoundsInCategory", categoryName)
            for _, sound in ipairs(listValues(rawSounds)) do
                local name = tostring(call(sound, "getName") or "")
                if name ~= "" and not index[name] then
                    index[name] = true
                    sounds[#sounds + 1] = {
                        name = name,
                        category = tostring(call(sound, "getCategory") or categoryName),
                    }
                end
            end
        end
    end
    PC_Util.sort(sounds, _compareSort3)
    Model.sfxCatalog = sounds
    return sounds
end

local function _compareSort4(left, right)
    if left == right then return false end
    if left == "ALL" then return true end
    if right == "ALL" then return false end
    return lower(left) < lower(right)
end

function Model.GetSFXCategories()
    if Model.sfxCategories then return Model.sfxCategories end
    local categories = { "ALL" }
    local seen = { ALL = true }
    for _, sound in ipairs(Model.GetSFXCatalog()) do
        local category = tostring(sound.category or "")
        if category ~= "" and not seen[category] then
            seen[category] = true
            categories[#categories + 1] = category
        end
    end
    PC_Util.sort(categories, _compareSort4)
    Model.sfxCategories = categories
    return categories
end

function Model.GetSFXEntries(category, query)
    local result = {}
    local wantedCategory = tostring(category or "ALL")
    local wantedQuery = lower(query)
    for _, sound in ipairs(Model.GetSFXCatalog()) do
        local categoryMatches = wantedCategory == "ALL" or sound.category == wantedCategory
        local searchMatches = wantedQuery == ""
            or string.find(lower(sound.name .. " " .. sound.category), wantedQuery, 1, true)
        if categoryMatches and searchMatches then
            result[#result + 1] = sound
        end
    end
    return result
end

function Model.RefreshSFXCatalog()
    Model.InvalidateSFXCatalog()
    return Model.GetSFXCatalog()
end

function Model.PlaySFX(name, player)
    name = tostring(name or "")
    if name == "" then return false, "sfx_unavailable" end
    Model.StopDialogue(player)
    Model.StopPerformance()
    Model.StopSFX()
    local known = staticCall(getSFXClass(), "isKnownSound", name)
    if known ~= true then return false, "sfx_unknown" end
    local ok = pcall(GameSounds.previewSound, name)
    return ok, ok and nil or "sfx_play_failed"
end

function Model.StopSFX()
    if not GameSounds or type(GameSounds.stopPreview) ~= "function" then
        return false
    end
    local ok = pcall(GameSounds.stopPreview)
    return ok
end

function Model.IsSFXPlaying()
    return staticCall(getSFXClass(), "isPreviewPlaying") == true
end

function Model.StopAll(player)
    Model.StopDialogue(player)
    Model.StopPerformance()
    Model.StopSFX()
end

return Model
