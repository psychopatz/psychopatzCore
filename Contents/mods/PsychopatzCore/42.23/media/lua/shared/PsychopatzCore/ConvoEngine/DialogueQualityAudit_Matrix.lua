-- DialogueQualityAudit_Matrix: 8-persona probe matrix and distinctness checks.
PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.ConvoEngine = PsychopatzCore.ConvoEngine or {}

local Dialogue = PsychopatzCore.ConvoEngine.Dialogue
local SocialBonds = PsychopatzCore.Actors and PsychopatzCore.Actors.SocialBonds
    or require "PsychopatzCore/Actors/PsychopatzSocialBonds"
local Audit = PsychopatzCore.ConvoEngine.DialogueQualityAudit

function Audit.BuildPersonaMatrix()
    local specs = {
        {
            id = "stranger_firstmeet",
            spec = {
                actorID = "probe_1", isFirstMeet = true,
                relationship = { approval = 0, respect = 0, familiarity = 0, state = "unknown" },
                channel = "in_person", hour = 14,
            },
        },
        {
            id = "colonist_following_admire",
            spec = {
                actorID = "probe_2", isColonist = true, isCompanion = true, sameFaction = true,
                relationship = { approval = 85, respect = 80, familiarity = 70, state = "friend" },
                liveState = { orderKind = "follow", followState = { mode = "follow_hold" } },
                channel = "in_person", hour = 14,
            },
        },
        {
            id = "colonist_following_despise",
            spec = {
                actorID = "probe_3", isColonist = true, isCompanion = true, sameFaction = true,
                relationship = { approval = -65, respect = -45, familiarity = 50, state = "enemy" },
                liveState = { orderKind = "follow", followState = { mode = "follow_hold" } },
                channel = "in_person", hour = 14,
            },
        },
        {
            id = "family_mother_warm",
            spec = {
                actorID = "probe_4", isColonist = true, isCompanion = true,
                listener = { name = "Elena Patz", isFemale = true },
                relationship = { approval = 90, respect = 75, familiarity = 100, bond = { class = "family", kind = "mother" } },
                channel = "in_person", hour = 10,
            },
        },
        {
            id = "family_father_estranged",
            spec = {
                actorID = "probe_5",
                listener = { name = "Marcus Patz", isFemale = false },
                relationship = { approval = -55, respect = -20, familiarity = 100, bond = { class = "family", kind = "father" } },
                channel = "in_person", hour = 16,
            },
        },
        {
            id = "lover_spouse_warm",
            spec = {
                actorID = "probe_6", isColonist = true,
                listener = { name = "Claire", isFemale = true },
                relationship = { approval = 92, respect = 80, familiarity = 100, bond = { class = "lover", kind = "spouse" } },
                channel = "in_person", hour = 19,
            },
        },
        {
            id = "nemesis_hostile",
            spec = {
                actorID = "probe_7", hostile = true,
                relationship = { approval = -90, respect = -30, familiarity = 60, bond = { class = "enmity", kind = "nemesis" } },
                channel = "in_person", hour = 21,
            },
        },
        {
            id = "trader_radio_weak",
            spec = {
                actorID = "probe_8", role = "trader",
                relationship = { approval = 10, respect = 10, familiarity = 15, state = "neutral" },
                channel = "radio", signalQuality = "weak", hour = 15,
            },
        },
    }
    local out = {}
    for i = 1, #specs do
        local ctx, tokens = SocialBonds.BuildDialogueContext(specs[i].spec)
        tokens["target.name"] = "Leo"
        tokens["slot.killer.name"] = "Vance"
        tokens["slot.faction.name"] = "Patz Collective"
        tokens["slot.item"] = "Bandage"
        tokens["slot.toll.amount"] = "50"
        tokens["slot.location"] = "West Point"
        tokens["slot.gossip_time"] = "yesterday"
        ctx.tokens = tokens
        out[i] = { id = specs[i].id, ctx = ctx, tokens = tokens }
    end
    return out
end

function Audit.ProbePoolDistinctness(poolID, matrix)
    matrix = matrix or Audit.BuildPersonaMatrix()
    local seenVariants = {}
    local seenLines = {}
    local uniqueVariants, uniqueLines = 0, 0
    local hits = {}
    local dlg = PsychopatzCore.ConvoEngine.Dialogue or Dialogue
    dlg.ResetAntiRepeat()
    for i = 1, #matrix do
        local p = matrix[i]
        local line, vid = dlg.Select(poolID, p.ctx, p.tokens, "probe:" .. p.id)
        hits[p.id] = { variantID = vid, line = line }
        if vid and not seenVariants[vid] then
            seenVariants[vid] = true
            uniqueVariants = uniqueVariants + 1
        end
        if type(line) == "string" and line ~= "" and not seenLines[line] then
            seenLines[line] = true
            uniqueLines = uniqueLines + 1
        end
    end
    return {
        poolID = poolID,
        personaCount = #matrix,
        uniqueVariants = uniqueVariants,
        uniqueLines = uniqueLines,
        hits = hits,
    }
end
