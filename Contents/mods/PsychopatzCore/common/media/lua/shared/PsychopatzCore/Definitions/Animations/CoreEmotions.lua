-- Built-in Core shared emotional expression registrations (self-registering drop-in).
-- Backed by shared .x clips under PsychopatzCore/common/media/anims_X/Bob/PC_Social/
-- and Core Portrait AnimSet XMLs under AnimSets/zombie/idle/PNC_PortraitCry*.xml.

local Animations = (PsychopatzCore and PsychopatzCore.Performance
    and PsychopatzCore.Performance.Animations)
    or require "PsychopatzCore/Performance/PsychopatzPerformanceAnimations"
if not Animations or type(Animations.Register) ~= "function" then
    return false
end

Animations.Register("social.cry_standing_quiet", {
    kind = "solo",
    label = "Cry (Standing - Quiet Weep)",
    description = "Standing quiet grief reaction wiping tears while talking or mourning.",
    aliases = { "cry", "cry_quiet" },
    durationMs = 3800,
    voiceEvent = "mood.sigh",
    portrait = { state = "cry_quiet", looped = false },
})

Animations.Register("social.cry_standing_sob", {
    kind = "solo",
    label = "Cry (Standing - Breakdown)",
    description = "Standing emotional breakdown with both hands over face and sobbing shoulders.",
    aliases = { "cry_sob" },
    durationMs = 4800,
    voiceEvent = "mood.sigh",
    portrait = { state = "cry_sob", looped = false },
})

Animations.Register("social.cry_crouch_huddle", {
    kind = "solo",
    label = "Cry (Crouching - Huddled)",
    description = "Sustained crouched huddle crying loop for prolonged mourning during conversation.",
    aliases = { "cry_crouch" },
    durationMs = 5000,
    voiceEvent = "mood.sigh",
    portrait = { state = "cry_crouch", looped = true },
})

Animations.Register("social.cry_kneel_collapse", {
    kind = "solo",
    label = "Cry (Kneeling - Devastated)",
    description = "Devastated kneeling grief loop with hands over face and heavy sobbing heaves.",
    aliases = { "cry_kneel" },
    durationMs = 5600,
    voiceEvent = "mood.sigh",
    portrait = { state = "cry_kneel", looped = true },
})

require "PsychopatzCore/Definitions/Animations/CoreEmotions_Positive"
require "PsychopatzCore/Definitions/Animations/CoreEmotions_Vulnerable"
require "PsychopatzCore/Definitions/Animations/CoreEmotions_Aversive"
require "PsychopatzCore/Definitions/Animations/CoreEmotions_Baseline"

return true
