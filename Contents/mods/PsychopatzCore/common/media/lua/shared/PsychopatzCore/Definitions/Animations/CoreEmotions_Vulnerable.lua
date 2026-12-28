-- Vulnerable feeling family (sad, afraid, guilty) variations + resting idle.
-- Self-registering drop-in module for PsychopatzCore.Performance.Animations.

local Animations = (PsychopatzCore and PsychopatzCore.Performance
    and PsychopatzCore.Performance.Animations)
    or require "PsychopatzCore/Performance/PsychopatzPerformanceAnimations"
if not Animations or type(Animations.Register) ~= "function" then
    return false
end

local ENTRIES = {
    -- SAD (emotion.sad - strictly standing upright for portrait crop readability)
    {
        id = "emotion.sad.v1",
        pool = "emotion.sad",
        intensity = "mild",
        label = "Sad v1 - Heavy Sigh",
        description = "Heavy downcast sigh with drooping shoulders.",
        durationMs = 2400,
        voiceEvent = "mood.sigh",
        portrait = { state = "emo_sad_v1", looped = false },
        live = { bump = "Emo_SadV1", sceneId = "emotion.sad.v1", category = "social", priority = 20, repeatMode = "once" },
    },
    {
        id = "emotion.sad.v2",
        pool = "emotion.sad",
        intensity = "moderate",
        label = "Sad v2 - Quiet Weep",
        description = "Standing quiet tear-wipe grief beat.",
        durationMs = 3800,
        voiceEvent = "mood.sigh",
        portrait = { state = "emo_sad_v2", looped = false },
        live = { bump = "Emo_SadV2", sceneId = "emotion.sad.v2", category = "social", priority = 20, repeatMode = "once" },
    },
    {
        id = "emotion.sad.v3",
        pool = "emotion.sad",
        intensity = "moderate",
        label = "Sad v3 - Rub Eyes",
        description = "Hand raised to brow and eyes with slow grieving head shake.",
        durationMs = 2500,
        voiceEvent = "mood.sigh",
        portrait = { state = "emo_sad_v3", looped = false },
        live = { bump = "Emo_SadV3", sceneId = "emotion.sad.v3", category = "social", priority = 20, repeatMode = "once" },
    },
    {
        id = "emotion.sad.v4",
        pool = "emotion.sad",
        intensity = "strong",
        label = "Sad v4 - Standing Sob",
        description = "Standing emotional breakdown sob with hands over face.",
        durationMs = 4800,
        voiceEvent = "mood.sigh",
        portrait = { state = "emo_sad_v4", looped = false },
        live = { bump = "Emo_SadV4", sceneId = "emotion.sad.v4", category = "social", priority = 22, repeatMode = "once" },
    },

    -- AFRAID (emotion.afraid)
    {
        id = "emotion.afraid.v1",
        pool = "emotion.afraid",
        intensity = "mild",
        label = "Afraid v1 - Nervous Glance",
        description = "Quick nervous side-to-side glance with hunched shoulders.",
        durationMs = 2200,
        voiceEvent = "combat.startle",
        portrait = { state = "emo_afraid_v1", looped = false },
        live = { bump = "Emo_AfraidV1", sceneId = "emotion.afraid.v1", category = "social", priority = 20, repeatMode = "once" },
    },
    {
        id = "emotion.afraid.v2",
        pool = "emotion.afraid",
        intensity = "moderate",
        label = "Afraid v2 - Tense Shiver",
        description = "Tense tremble with hugged shoulders.",
        durationMs = 3100,
        voiceEvent = "mood.shiver",
        portrait = { state = "emo_afraid_v2", looped = false },
        live = { bump = "Emo_AfraidV2", sceneId = "emotion.afraid.v2", category = "social", priority = 20, repeatMode = "once" },
    },
    {
        id = "emotion.afraid.v3",
        pool = "emotion.afraid",
        intensity = "moderate",
        label = "Afraid v3 - Defensive Flinch",
        description = "Defensive both-hands-up flinch with head recoil.",
        durationMs = 2000,
        voiceEvent = "combat.startle",
        portrait = { state = "emo_afraid_v3", looped = false },
        live = { bump = "Emo_AfraidV3", sceneId = "emotion.afraid.v3", category = "social", priority = 20, repeatMode = "once" },
    },
    {
        id = "emotion.afraid.v4",
        pool = "emotion.afraid",
        intensity = "strong",
        label = "Afraid v4 - Sharp Startle",
        description = "Sharp spooked startle recoil for high-stakes fear.",
        durationMs = 3400,
        voiceEvent = "combat.startle",
        portrait = { state = "emo_afraid_v4", looped = false },
        live = { bump = "Emo_AfraidV4", sceneId = "emotion.afraid.v4", category = "social", priority = 22, repeatMode = "once" },
    },

    -- GUILTY (emotion.guilty)
    {
        id = "emotion.guilty.v1",
        pool = "emotion.guilty",
        intensity = "mild",
        label = "Guilty v1 - Downcast",
        description = "Downcast eyes with slight hunched shrug.",
        durationMs = 2300,
        voiceEvent = "mood.sigh",
        portrait = { state = "emo_guilty_v1", looped = false },
        live = { bump = "Emo_GuiltyV1", sceneId = "emotion.guilty.v1", category = "social", priority = 20, repeatMode = "once" },
    },
    {
        id = "emotion.guilty.v2",
        pool = "emotion.guilty",
        intensity = "moderate",
        label = "Guilty v2 - Collar Tug",
        description = "Uncomfortable nervous collar tug.",
        durationMs = 3100,
        voiceEvent = "mood.sigh",
        portrait = { state = "emo_guilty_v2", looped = false },
        live = { bump = "Emo_GuiltyV2", sceneId = "emotion.guilty.v2", category = "social", priority = 20, repeatMode = "once" },
    },
    {
        id = "emotion.guilty.v3",
        pool = "emotion.guilty",
        intensity = "moderate",
        label = "Guilty v3 - Neck Rub",
        description = "Sheepishly rubbing the back of the neck with gaze averted.",
        durationMs = 2500,
        voiceEvent = "mood.sigh",
        portrait = { state = "emo_guilty_v3", looped = false },
        live = { bump = "Emo_GuiltyV3", sceneId = "emotion.guilty.v3", category = "social", priority = 20, repeatMode = "once" },
    },
    {
        id = "emotion.guilty.v4",
        pool = "emotion.guilty",
        intensity = "strong",
        label = "Guilty v4 - Apologetic Facepalm",
        description = "Hand over brow with deep apologetic head-drop.",
        durationMs = 2500,
        voiceEvent = "mood.sigh",
        portrait = { state = "emo_guilty_v4", looped = false },
        live = { bump = "Emo_GuiltyV4", sceneId = "emotion.guilty.v4", category = "social", priority = 22, repeatMode = "once" },
    },

    -- VULNERABLE FAMILY RESTING IDLE
    {
        id = "idle.vulnerable",
        pool = "idle.mood",
        label = "Idle (Vulnerable Family)",
        description = "Looped resting portrait idle with rounded shoulders and downcast cant.",
        aliases = { "idle_vulnerable" },
        durationMs = 4000,
        tags = { "idle", "vulnerable" },
        portrait = { state = "idle_vulnerable", looped = true },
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
