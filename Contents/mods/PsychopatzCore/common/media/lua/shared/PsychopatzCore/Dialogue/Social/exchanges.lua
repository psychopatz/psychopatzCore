-- Core exchange pools defined via Dialogue.Define.
-- Self-registering Lua Dialogue pack.
-- Pure ASCII, self-registering via PsychopatzCore.ConvoEngine.Dialogue.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

local function single(id, line)
    return { { id = id, tier = "fallback", lines = { line } } }
end

Dialogue.Define({
    owner = "PsychopatzCore",
    poolMeta = {
        ["offer.question.activity"] = { feelingPolicy = "utility" },
        ["offer.question.wellbeing"] = { feelingPolicy = "utility" },
        ["offer.question.identity"] = { feelingPolicy = "utility" },
        ["question.date"] = { feelingPolicy = "utility" },
        ["question.time"] = { feelingPolicy = "utility" },
        ["question.weather"] = { feelingPolicy = "utility" },
        ["question.wellbeing_detail"] = { feelingPolicy = "utility" },
        ["question.identity_faction"] = { feelingPolicy = "utility" },
        ["question.identity_nickname"] = { feelingPolicy = "utility" },
        ["question.identity_surname"] = { feelingPolicy = "utility" },
        ["interaction.world_event.warning_flavor"] = { feelingPolicy = "utility" },
    },
    pools = {
        ["offer.question.activity"] = single("cx_q_act", "What have you been doing?"),
        ["offer.question.wellbeing"] = single("cx_q_wb", "How are you feeling?"),
        ["question.date"] = single("cx_q_date", "What's today's date?"),
        ["question.time"] = single("cx_q_time", "What time is it?"),
        ["question.weather"] = single("cx_q_weather", "How is the weather?"),
        ["question.wellbeing_detail"] = single("cx_q_wbd", "What's wrong?"),

        ["offer.question.identity"] = single("cx_id_who", "Who are you?"),
        ["question.identity_faction"] = single("cx_id_fac", "Who are you with?"),
        ["question.identity_nickname"] = single("cx_id_nick", "What do people call you?"),
        ["question.identity_surname"] = single("cx_id_sur", "What's your surname?"),

        ["interaction.world_event.warning"] = {
            { id = "cx_wew_afraid", when = { feeling = "afraid" }, lines = { "Get back - something bad's headed straight for us!" } },
            { id = "cx_wew_angry", when = { feeling = "angry" }, lines = { "Weapons up - we've got incoming!" } },
            { id = "cx_wew_g", when = { feelingFamily = "aversive" }, lines = { "Stay sharp. We've got trouble." } },
            { id = "cx_wew_t", when = { topic = "terse" }, lines = { "Heads up!" } },
            { id = "cx_wew_w", when = { feelingFamily = "positive" }, lines = { "Stay close. Something's wrong out there." } },
            { id = "cx_wew_n", tier = "fallback", lines = { "Heads up. Something's wrong out there." } },
        },
        ["interaction.world_event.warning_flavor"] = {
            { id = "cx_wewf_g", when = { socialStyle = { "guarded", "withdrawn", "hostile" } }, lines = { "The NPC stiffens and watches the approaches." } },
            { id = "cx_wewf_t", when = { topic = "terse" }, lines = { "The NPC jerks a warning gesture." } },
            { id = "cx_wewf_w", when = { socialStyle = { "warm", "friendly", "protective" } }, lines = { "The NPC motions for the others to stay close." } },
            { id = "cx_wewf_n", tier = "fallback", lines = { "The NPC snaps to attention and scans the area." } },
        },
    },
})
