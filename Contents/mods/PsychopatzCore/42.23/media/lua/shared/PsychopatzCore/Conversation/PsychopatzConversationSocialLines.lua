-- Unified, adopter-extensible conversation switching, resuming, and closing
-- (farewell) line resolver.
--
-- Adopters with richer semantic catalogs (such as ProjectHoomans'
-- ConversationSwitchAndFarewell) register a provider via RegisterProvider()
-- so ALL conversation surfaces (ProjectHoomans, DTLive, DTAbstract) share
-- one single pipeline with zero split systems. Standalone callers fall back
-- cleanly to the compact tone-aware pools below.

PsychopatzCore = PsychopatzCore or {}
PsychopatzCore.Conversation = rawget(PsychopatzCore, "Conversation") or {}
PsychopatzCore.Conversation.SocialLines = PsychopatzCore.Conversation.SocialLines or {}

local SocialLines = PsychopatzCore.Conversation.SocialLines
SocialLines._provider = SocialLines._provider or nil

local function hashPick(list, seed)
    if type(list) ~= "table" or #list == 0 then return nil end
    local text = tostring(seed or "")
    local hash = 0
    for i = 1, #text do
        hash = (hash * 31 + string.byte(text, i)) % 2147483647
    end
    return list[(hash % #list) + 1]
end

local function classifyTone(context)
    local rel = type(context and context.relationship) == "table" and context.relationship or {}
    local approval = tonumber(rel.approval) or 0
    local trust = tonumber(rel.trust) or 0
    if rel.hostile == true or approval <= -15 or trust <= -10 then return "hostile" end
    if approval >= 45 or trust >= 35 then return "friendly" end
    if approval < 10 then return "cautious" end
    return "neutral"
end

local SWITCH_SAY = {
    friendly = { "Hold on, let me talk to them for a sec.", "Give me a moment with them." },
    neutral = { "Hold on, let me speak to them.", "One moment." },
    cautious = { "Hold on, need a word with them.", "Wait here a second." },
    hostile = { "Wait there. Talking to them.", "Hold on." },
}

local SWITCH_ACK = {
    friendly = { "Sure, go ahead.", "Take your time." },
    neutral = { "Go ahead.", "Alright." },
    cautious = { "Fine. Make it quick.", "Alright, I'm watching." },
    hostile = { "Whatever. Don't try anything.", "Make it fast." },
}

local RESUME_LINES = {
    friendly = { "Back with me?", "Good to have you back. What else?" },
    neutral = { "Finished talking to them?", "Back again. What do you need?" },
    cautious = { "Done over there?", "Anything else?" },
    hostile = { "What now?", "You done wasting my time?" },
}

local FAREWELL_PLAYER = {
    friendly = { "Take care out there.", "Catch you later." },
    neutral = { "That's all for now.", "Stay safe." },
    cautious = { "I'm heading out.", "We're done here." },
    hostile = { "I'm leaving.", "Forget it." },
}

local FAREWELL_REPLY = {
    friendly = { "Stay safe out there. Always good talking.", "You too. Stop by anytime." },
    neutral = { "Stay safe.", "Safe travels." },
    cautious = { "Watch yourself out there.", "Right. Keep moving." },
    hostile = { "Good riddance.", "Get out of here." },
}

function SocialLines.RegisterProvider(provider)
    if type(provider) == "table" then
        SocialLines._provider = provider
        return true
    end
    SocialLines._provider = nil
    return false
end

function SocialLines.ResolvePauseSwitch(context, seed)
    local p = SocialLines._provider
    if p and type(p.ResolvePauseSwitch) == "function" then
        local ok, sayText, ackText = pcall(p.ResolvePauseSwitch, context, seed)
        if ok and sayText and ackText and sayText ~= "" and ackText ~= "" then
            return tostring(sayText), tostring(ackText)
        end
    end
    local tone = classifyTone(context)
    return hashPick(SWITCH_SAY[tone] or SWITCH_SAY.neutral, tostring(seed) .. ":say"),
        hashPick(SWITCH_ACK[tone] or SWITCH_ACK.neutral, tostring(seed) .. ":ack")
end

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"
local SocialBonds = require "PsychopatzCore/Actors/PsychopatzSocialBonds"
require "PsychopatzCore/Dialogue/Social/env_hooks"
require "PsychopatzCore/Dialogue/Social/opening"
require "PsychopatzCore/Dialogue/Social/farewell"

local function buildCoreDialogueCtx(context, seed)
    local rel = type(context and context.relationship) == "table" and context.relationship or {}
    local mode = context and (context.conversationMode or context.mode or context.channel) or "in_person"
    return SocialBonds.BuildDialogueContext({
        actorID = seed or (context and (context.npcID or context.actorID)),
        actor = type(context and context.entry) == "table" and context.entry or {
            id = context and (context.npcID or context.actorID),
            name = context and context.npcName,
            role = context and (context.traderRole or context.role or context.roleID or context.npcType),
            traits = context and context.traits,
        },
        listener = {
            name = context and (context.playerAddressName or context.playerFirstName),
            isFemale = context and context.playerIsFemale,
        },
        relationship = rel,
        relationshipState = context and (context.conversationRelationshipID or context.relationshipState or rel.state),
        bond = (context and context.bond) or rel.bond,
        role = context and (context.traderRole or context.role or context.roleID or context.npcType),
        traits = context and context.traits,
        liveState = context and context.npcState,
        channel = (tostring(mode) == "radio") and "radio" or "in_person",
        timeOfDay = context and (context.timeOfDay or context.conversationTimeID or context.timeBand),
        hour = context and context.hour,
        factionName = context and context.factionName,
    })
end

function SocialLines.ResolveResume(context, seed)
    local p = SocialLines._provider
    if p and type(p.ResolveResume) == "function" then
        local ok, line = pcall(p.ResolveResume, context, seed)
        if ok and type(line) == "string" and line ~= "" then
            return line
        end
    end
    local dCtx, tokens = buildCoreDialogueCtx(context, seed)
    local line = Dialogue.Select("actor.opening.resume", dCtx, tokens, tostring(seed) .. ":resume")
    if type(line) == "string" and line ~= "" then return line end
    local tone = classifyTone(context)
    return hashPick(RESUME_LINES[tone] or RESUME_LINES.neutral, tostring(seed) .. ":resume")
end

function SocialLines.ResolveFarewell(context, seed)
    local p = SocialLines._provider
    if p and type(p.ResolveFarewell) == "function" then
        local ok, res = pcall(p.ResolveFarewell, context, seed)
        if ok and type(res) == "table" and res.npcReply and res.npcReply ~= "" then
            return {
                playerLine = tostring(res.playerLine or "Stay safe."),
                npcReply = tostring(res.npcReply),
            }
        end
    end
    local dCtx, tokens = buildCoreDialogueCtx(context, seed)
    local pLine = Dialogue.Select("actor.farewell.player", dCtx, tokens, tostring(seed) .. ":p")
    local nRes = Dialogue.Compose("actor.farewell", dCtx)
    if pLine and nRes and nRes.reply and nRes.reply ~= "" then
        return { playerLine = pLine, npcReply = nRes.reply }
    end
    local tone = classifyTone(context)
    return {
        playerLine = hashPick(FAREWELL_PLAYER[tone] or FAREWELL_PLAYER.neutral, tostring(seed) .. ":p"),
        npcReply = hashPick(FAREWELL_REPLY[tone] or FAREWELL_REPLY.neutral, tostring(seed) .. ":r"),
    }
end

return SocialLines
