-- Positive feeling family (happy, grateful, flirty, proud) variations + resting idle.
-- Self-registering drop-in module for PsychopatzCore.Performance.Animations.

local Animations = (PsychopatzCore and PsychopatzCore.Performance
    and PsychopatzCore.Performance.Animations)
    or require "PsychopatzCore/Performance/PsychopatzPerformanceAnimations"
if not Animations or type(Animations.Register) ~= "function" then
    return false
end

local ENTRIES = {
    -- HAPPY (emotion.happy)
    {
        id = "emotion.happy.v1",
        pool = "emotion.happy",
        intensity = "mild",
        label = "Happy v1 - Warm Nod",
        description = "Warm buoyant double-nod with relaxed shoulder lift.",
        durationMs = 2000,
        voiceEvent = "mood.relief",
        portrait = { state = "emo_happy_v1", looped = false },
        live = { bump = "Emo_HappyV1", sceneId = "emotion.happy.v1", category = "social", priority = 20, repeatMode = "once" },
    },
    {
        id = "emotion.happy.v2",
        pool = "emotion.happy",
        intensity = "moderate",
        label = "Happy v2 - Upbeat Wave",
        description = "Upbeat open-hand welcome gesture.",
        durationMs = 1700,
        voiceEvent = "social.greet",
        portrait = { state = "emo_happy_v2", looped = false },
        live = { bump = "Emo_HappyV2", sceneId = "emotion.happy.v2", category = "social", priority = 20, repeatMode = "once" },
    },
    {
        id = "emotion.happy.v3",
        pool = "emotion.happy",
        intensity = "moderate",
        label = "Happy v3 - Hearty Laugh",
        description = "Hearty chest-up chuckle and laugh sway.",
        durationMs = 2300,
        voiceEvent = "mood.relief",
        portrait = { state = "emo_happy_v3", looped = false },
        live = { bump = "Emo_HappyV3", sceneId = "emotion.happy.v3", category = "social", priority = 20, repeatMode = "once" },
    },
    {
        id = "emotion.happy.v4",
        pool = "emotion.happy",
        intensity = "strong",
        label = "Happy v4 - Celebratory Clap",
        description = "Enthusiastic celebratory clap for high-stakes happy beats.",
        durationMs = 1500,
        voiceEvent = "mood.relief",
        portrait = { state = "emo_happy_v4", looped = false },
        live = { bump = "Emo_HappyV4", sceneId = "emotion.happy.v4", category = "social", priority = 22, repeatMode = "once" },
    },

    -- GRATEFUL (emotion.grateful)
    {
        id = "emotion.grateful.v1",
        pool = "emotion.grateful",
        intensity = "mild",
        label = "Grateful v1 - Sincere Bow",
        description = "Sincere slow bow and appreciative nod.",
        durationMs = 2200,
        voiceEvent = "mood.relief",
        portrait = { state = "emo_grateful_v1", looped = false },
        live = { bump = "Emo_GratefulV1", sceneId = "emotion.grateful.v1", category = "social", priority = 20, repeatMode = "once" },
    },
    {
        id = "emotion.grateful.v2",
        pool = "emotion.grateful",
        intensity = "moderate",
        label = "Grateful v2 - Hand Over Heart",
        description = "Heartfelt hand-over-heart nod of gratitude.",
        durationMs = 2300,
        voiceEvent = "mood.relief",
        portrait = { state = "emo_grateful_v2", looped = false },
        live = { bump = "Emo_GratefulV2", sceneId = "emotion.grateful.v2", category = "social", priority = 20, repeatMode = "once" },
    },
    {
        id = "emotion.grateful.v3",
        pool = "emotion.grateful",
        intensity = "moderate",
        label = "Grateful v3 - Warm Thanks",
        description = "Classic warm thank-you gesture.",
        durationMs = 1600,
        voiceEvent = "mood.relief",
        portrait = { state = "emo_grateful_v3", looped = false },
        live = { bump = "Emo_GratefulV3", sceneId = "emotion.grateful.v3", category = "social", priority = 20, repeatMode = "once" },
    },
    {
        id = "emotion.grateful.v4",
        pool = "emotion.grateful",
        intensity = "strong",
        label = "Grateful v4 - Clasped Chest",
        description = "Both hands pressed together at upper chest in deep gratitude.",
        durationMs = 2400,
        voiceEvent = "mood.relief",
        portrait = { state = "emo_grateful_v4", looped = false },
        live = { bump = "Emo_GratefulV4", sceneId = "emotion.grateful.v4", category = "social", priority = 22, repeatMode = "once" },
    },

    -- FLIRTY (emotion.flirty)
    {
        id = "emotion.flirty.v1",
        pool = "emotion.flirty",
        intensity = "mild",
        label = "Flirty v1 - Playful Tilt",
        description = "Playful tilted head and slow lingering gaze.",
        durationMs = 2300,
        voiceEvent = "social.whisper",
        portrait = { state = "emo_flirty_v1", looped = false },
        live = { bump = "Emo_FlirtyV1", sceneId = "emotion.flirty.v1", category = "social", priority = 20, repeatMode = "once" },
    },
    {
        id = "emotion.flirty.v2",
        pool = "emotion.flirty",
        intensity = "moderate",
        label = "Flirty v2 - Coy Glance",
        description = "Coy glance away with hand raised near neck and hair.",
        durationMs = 2300,
        voiceEvent = "social.whisper",
        portrait = { state = "emo_flirty_v2", looped = false },
        live = { bump = "Emo_FlirtyV2", sceneId = "emotion.flirty.v2", category = "social", priority = 20, repeatMode = "once" },
    },
    {
        id = "emotion.flirty.v3",
        pool = "emotion.flirty",
        intensity = "moderate",
        label = "Flirty v3 - Smooth Lean-In",
        description = "Confident chin-rest and smooth lean-in.",
        durationMs = 2400,
        voiceEvent = "social.whisper",
        portrait = { state = "emo_flirty_v3", looped = false },
        live = { bump = "Emo_FlirtyV3", sceneId = "emotion.flirty.v3", category = "social", priority = 20, repeatMode = "once" },
    },
    {
        id = "emotion.flirty.v4",
        pool = "emotion.flirty",
        intensity = "strong",
        label = "Flirty v4 - Blown Kiss",
        description = "Playful blown kiss from lips outward.",
        durationMs = 2300,
        voiceEvent = "social.whisper",
        portrait = { state = "emo_flirty_v4", looped = false },
        live = { bump = "Emo_FlirtyV4", sceneId = "emotion.flirty.v4", category = "social", priority = 22, repeatMode = "once" },
    },

    -- PROUD (emotion.proud)
    {
        id = "emotion.proud.v1",
        pool = "emotion.proud",
        intensity = "mild",
        label = "Proud v1 - Chin Up",
        description = "Chin-up confident posture lift.",
        durationMs = 2100,
        voiceEvent = "mood.relief",
        portrait = { state = "emo_proud_v1", looped = false },
        live = { bump = "Emo_ProudV1", sceneId = "emotion.proud.v1", category = "social", priority = 20, repeatMode = "once" },
    },
    {
        id = "emotion.proud.v2",
        pool = "emotion.proud",
        intensity = "moderate",
        label = "Proud v2 - Chest Tap",
        description = "Confident double chest-tap boast.",
        durationMs = 2200,
        voiceEvent = "mood.relief",
        portrait = { state = "emo_proud_v2", looped = false },
        live = { bump = "Emo_ProudV2", sceneId = "emotion.proud.v2", category = "social", priority = 20, repeatMode = "once" },
    },
    {
        id = "emotion.proud.v3",
        pool = "emotion.proud",
        intensity = "moderate",
        label = "Proud v3 - Crisp Salute",
        description = "Crisp proud formal salute stance.",
        durationMs = 2200,
        voiceEvent = "mood.relief",
        portrait = { state = "emo_proud_v3", looped = false },
        live = { bump = "Emo_ProudV3", sceneId = "emotion.proud.v3", category = "social", priority = 20, repeatMode = "once" },
    },
    {
        id = "emotion.proud.v4",
        pool = "emotion.proud",
        intensity = "strong",
        label = "Proud v4 - Triumph Fist",
        description = "Broad triumphant raised fist pump.",
        durationMs = 2300,
        voiceEvent = "mood.relief",
        portrait = { state = "emo_proud_v4", looped = false },
        live = { bump = "Emo_ProudV4", sceneId = "emotion.proud.v4", category = "social", priority = 22, repeatMode = "once" },
    },

    -- POSITIVE FAMILY RESTING IDLE
    {
        id = "idle.positive",
        pool = "idle.mood",
        label = "Idle (Positive Family)",
        description = "Looped resting portrait idle with relaxed open shoulders and warm posture.",
        aliases = { "idle_positive" },
        durationMs = 3600,
        tags = { "idle", "positive" },
        portrait = { state = "idle_positive", looped = true },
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
