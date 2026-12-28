-- Baseline feeling family (calm) variations + resting idle.
-- Self-registering drop-in module for PsychopatzCore.Performance.Animations.

local Animations = (PsychopatzCore and PsychopatzCore.Performance
    and PsychopatzCore.Performance.Animations)
    or require "PsychopatzCore/Performance/PsychopatzPerformanceAnimations"
if not Animations or type(Animations.Register) ~= "function" then
    return false
end

local ENTRIES = {
    -- CALM (emotion.calm)
    {
        id = "emotion.calm.v1",
        pool = "emotion.calm",
        intensity = "mild",
        label = "Calm v1 - Attentive Nod",
        description = "Subtle attentive speaking nod.",
        durationMs = 1900,
        voiceEvent = "social.whisper",
        portrait = { state = "emo_calm_v1", looped = false },
        live = { bump = "Emo_CalmV1", sceneId = "emotion.calm.v1", category = "social", priority = 18, repeatMode = "once" },
    },
    {
        id = "emotion.calm.v2",
        pool = "emotion.calm",
        intensity = "moderate",
        label = "Calm v2 - Conversational Beat",
        description = "Relaxed open-palm conversational beat.",
        durationMs = 2200,
        voiceEvent = "social.whisper",
        portrait = { state = "emo_calm_v2", looped = false },
        live = { bump = "Emo_CalmV2", sceneId = "emotion.calm.v2", category = "social", priority = 18, repeatMode = "once" },
    },
    {
        id = "emotion.calm.v3",
        pool = "emotion.calm",
        intensity = "moderate",
        label = "Calm v3 - Weight Shift",
        description = "Natural relaxed weight-shift conversational beat.",
        durationMs = 3600,
        voiceEvent = "social.whisper",
        portrait = { state = "emo_calm_v3", looped = false },
        live = { bump = "Emo_CalmV3", sceneId = "emotion.calm.v3", category = "social", priority = 18, repeatMode = "once" },
    },
    {
        id = "emotion.calm.v4",
        pool = "emotion.calm",
        intensity = "strong",
        label = "Calm v4 - Thoughtful Listen",
        description = "Thoughtful chin-tilt attentive listening beat.",
        durationMs = 2300,
        voiceEvent = "social.whisper",
        portrait = { state = "emo_calm_v4", looped = false },
        live = { bump = "Emo_CalmV4", sceneId = "emotion.calm.v4", category = "social", priority = 18, repeatMode = "once" },
    },

    -- BASELINE FAMILY RESTING IDLE
    {
        id = "idle.calm",
        pool = "idle.mood",
        label = "Idle (Calm Baseline)",
        description = "Looped natural attentive conversational resting portrait idle.",
        aliases = { "idle_calm" },
        durationMs = 3800,
        tags = { "idle", "baseline", "calm" },
        portrait = { state = "idle_calm", looped = true },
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
