-- Aversive feeling family (annoyed, angry, disgust, suspicious) variations + resting idle.
-- Self-registering drop-in module for PsychopatzCore.Performance.Animations.

local Animations = (PsychopatzCore and PsychopatzCore.Performance
    and PsychopatzCore.Performance.Animations)
    or require "PsychopatzCore/Performance/PsychopatzPerformanceAnimations"
if not Animations or type(Animations.Register) ~= "function" then
    return false
end

local ENTRIES = {
    -- ANGRY (emotion.angry)
    {
        id = "emotion.angry.v1",
        pool = "emotion.angry",
        intensity = "mild",
        label = "Angry v1 - Stern Glare",
        description = "Stern jaw-set head tilt with tense forward glare.",
        durationMs = 2100,
        voiceEvent = "social.tsk",
        portrait = { state = "emo_angry_v1", looped = false },
        live = { bump = "Emo_AngryV1", sceneId = "emotion.angry.v1", category = "social", priority = 20, repeatMode = "once" },
    },
    {
        id = "emotion.angry.v2",
        pool = "emotion.angry",
        intensity = "moderate",
        label = "Angry v2 - Emphatic Point",
        description = "Sharp dismissive chop and emphatic forward point.",
        durationMs = 2100,
        voiceEvent = "social.shout",
        portrait = { state = "emo_angry_v2", looped = false },
        live = { bump = "Emo_AngryV2", sceneId = "emotion.angry.v2", category = "social", priority = 20, repeatMode = "once" },
    },
    {
        id = "emotion.angry.v3",
        pool = "emotion.angry",
        intensity = "moderate",
        label = "Angry v3 - Insult Sneer",
        description = "Hostile upper-body insult gesture.",
        durationMs = 1700,
        voiceEvent = "social.shout",
        portrait = { state = "emo_angry_v3", looped = false },
        live = { bump = "Emo_AngryV3", sceneId = "emotion.angry.v3", category = "social", priority = 20, repeatMode = "once" },
    },
    {
        id = "emotion.angry.v4",
        pool = "emotion.angry",
        intensity = "strong",
        label = "Angry v4 - Emphatic Shout",
        description = "Emphatic forward shout for high-stakes anger.",
        durationMs = 1900,
        voiceEvent = "social.shout",
        portrait = { state = "emo_angry_v4", looped = false },
        live = { bump = "Emo_AngryV4", sceneId = "emotion.angry.v4", category = "social", priority = 22, repeatMode = "once" },
    },

    -- DISGUST (emotion.disgust)
    {
        id = "emotion.disgust.v1",
        pool = "emotion.disgust",
        intensity = "mild",
        label = "Disgust v1 - Subtle Recoil",
        description = "Subtle recoil with chin pulled back and gaze averted.",
        durationMs = 2100,
        voiceEvent = "social.tsk",
        portrait = { state = "emo_disgust_v1", looped = false },
        live = { bump = "Emo_DisgustV1", sceneId = "emotion.disgust.v1", category = "social", priority = 20, repeatMode = "once" },
    },
    {
        id = "emotion.disgust.v2",
        pool = "emotion.disgust",
        intensity = "moderate",
        label = "Disgust v2 - Wave Off",
        description = "Hand wave-off in front of face with head avert.",
        durationMs = 2200,
        voiceEvent = "social.tsk",
        portrait = { state = "emo_disgust_v2", looped = false },
        live = { bump = "Emo_DisgustV2", sceneId = "emotion.disgust.v2", category = "social", priority = 20, repeatMode = "once" },
    },
    {
        id = "emotion.disgust.v3",
        pool = "emotion.disgust",
        intensity = "moderate",
        label = "Disgust v3 - Bad Smell",
        description = "Strong grimace and bad-smell recoil.",
        durationMs = 3300,
        voiceEvent = "social.tsk",
        portrait = { state = "emo_disgust_v3", looped = false },
        live = { bump = "Emo_DisgustV3", sceneId = "emotion.disgust.v3", category = "social", priority = 20, repeatMode = "once" },
    },
    {
        id = "emotion.disgust.v4",
        pool = "emotion.disgust",
        intensity = "strong",
        label = "Disgust v4 - Revulsion Gag",
        description = "Strong revulsion lean-back gag reaction.",
        durationMs = 3600,
        voiceEvent = "social.tsk",
        portrait = { state = "emo_disgust_v4", looped = false },
        live = { bump = "Emo_DisgustV4", sceneId = "emotion.disgust.v4", category = "social", priority = 22, repeatMode = "once" },
    },

    -- ANNOYED (emotion.annoyed)
    {
        id = "emotion.annoyed.v1",
        pool = "emotion.annoyed",
        intensity = "mild",
        label = "Annoyed v1 - Impatient Tilt",
        description = "Slow impatient head-tilt and eye-roll sway.",
        durationMs = 2100,
        voiceEvent = "mood.bored",
        portrait = { state = "emo_annoyed_v1", looped = false },
        live = { bump = "Emo_AnnoyedV1", sceneId = "emotion.annoyed.v1", category = "social", priority = 20, repeatMode = "once" },
    },
    {
        id = "emotion.annoyed.v2",
        pool = "emotion.annoyed",
        intensity = "moderate",
        label = "Annoyed v2 - Bridge of Nose",
        description = "Exasperated bridge-of-nose pinch.",
        durationMs = 3500,
        voiceEvent = "mood.sigh",
        portrait = { state = "emo_annoyed_v2", looped = false },
        live = { bump = "Emo_AnnoyedV2", sceneId = "emotion.annoyed.v2", category = "social", priority = 20, repeatMode = "once" },
    },
    {
        id = "emotion.annoyed.v3",
        pool = "emotion.annoyed",
        intensity = "moderate",
        label = "Annoyed v3 - Brush Off",
        description = "Dismissive palm-down brush-off wave.",
        durationMs = 2100,
        voiceEvent = "social.tsk",
        portrait = { state = "emo_annoyed_v3", looped = false },
        live = { bump = "Emo_AnnoyedV3", sceneId = "emotion.annoyed.v3", category = "social", priority = 20, repeatMode = "once" },
    },
    {
        id = "emotion.annoyed.v4",
        pool = "emotion.annoyed",
        intensity = "strong",
        label = "Annoyed v4 - Enough Cut-Off",
        description = "Sharp stop cut-off gesture.",
        durationMs = 2000,
        voiceEvent = "social.tsk",
        portrait = { state = "emo_annoyed_v4", looped = false },
        live = { bump = "Emo_AnnoyedV4", sceneId = "emotion.annoyed.v4", category = "social", priority = 22, repeatMode = "once" },
    },

    -- SUSPICIOUS (emotion.suspicious)
    {
        id = "emotion.suspicious.v1",
        pool = "emotion.suspicious",
        intensity = "mild",
        label = "Suspicious v1 - Head Cant",
        description = "Narrowed head-cant with slight step-back lean.",
        durationMs = 2200,
        voiceEvent = "social.whisper",
        portrait = { state = "emo_suspicious_v1", looped = false },
        live = { bump = "Emo_SuspiciousV1", sceneId = "emotion.suspicious.v1", category = "social", priority = 20, repeatMode = "once" },
    },
    {
        id = "emotion.suspicious.v2",
        pool = "emotion.suspicious",
        intensity = "moderate",
        label = "Suspicious v2 - Chin Scrutiny",
        description = "Hand-on-chin scrutinizing gaze.",
        durationMs = 2400,
        voiceEvent = "social.whisper",
        portrait = { state = "emo_suspicious_v2", looped = false },
        live = { bump = "Emo_SuspiciousV2", sceneId = "emotion.suspicious.v2", category = "social", priority = 20, repeatMode = "once" },
    },
    {
        id = "emotion.suspicious.v3",
        pool = "emotion.suspicious",
        intensity = "moderate",
        label = "Suspicious v3 - Side-Eye",
        description = "Side-eye shoulder turn with sharp guarded glance.",
        durationMs = 2300,
        voiceEvent = "social.whisper",
        portrait = { state = "emo_suspicious_v3", looped = false },
        live = { bump = "Emo_SuspiciousV3", sceneId = "emotion.suspicious.v3", category = "social", priority = 20, repeatMode = "once" },
    },
    {
        id = "emotion.suspicious.v4",
        pool = "emotion.suspicious",
        intensity = "strong",
        label = "Suspicious v4 - Guarded Hold",
        description = "Guarded raised-palm warning hold.",
        durationMs = 2300,
        voiceEvent = "social.tsk",
        portrait = { state = "emo_suspicious_v4", looped = false },
        live = { bump = "Emo_SuspiciousV4", sceneId = "emotion.suspicious.v4", category = "social", priority = 22, repeatMode = "once" },
    },

    -- AVERSIVE FAMILY RESTING IDLE
    {
        id = "idle.aversive",
        pool = "idle.mood",
        label = "Idle (Aversive Family)",
        description = "Looped resting portrait idle with squared tense shoulders and forward glare.",
        aliases = { "idle_aversive" },
        durationMs = 3600,
        tags = { "idle", "aversive" },
        portrait = { state = "idle_aversive", looped = true },
    },
}

for i = 1, #ENTRIES do
    local e = ENTRIES[i]
    local playerSpec = e.player
    if playerSpec == nil then
        local emoName, emoVer = string.match(tostring(e.id or ""), "^emotion%.([^%.]+)%.(v%d+)$")
        if emoName and emoVer then
            playerSpec = { style = "emo_" .. emoName, role = "Solo", phase = emoVer }
        end
    end
    Animations.Register(e.id, {
        kind = "solo",
        pool = e.pool,
        intensity = e.intensity,
        label = e.label,
        description = e.description,
        aliases = e.aliases,
        tags = e.tags,
        durationMs = e.durationMs,
        voiceEvent = e.voiceEvent,
        portrait = e.portrait,
        live = e.live,
        player = playerSpec,
    })
end

return true
